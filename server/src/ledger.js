// Provenance des Jetons d'Empire. Le solde reste celui du jeu : ce registre dit seulement
// quels lots le composent (donnés ou achetés) et consomme les plus anciens d'abord.

/** Reste d'un lot acheté, dans la transaction ou sous le verrou du monde. */
export async function purchaseLeft(c, purchaseId) {
  return (await c.query('SELECT left_qty FROM token_lots WHERE purchase_id=$1', [purchaseId])).rows[0]?.left_qty ?? 0;
}

async function spend(c, worldId, hid, qty) {
  await c.query(`WITH open AS (
      SELECT id, sum(left_qty) OVER (ORDER BY id) - left_qty AS older FROM token_lots
      WHERE world_id=$1 AND holding_id=$2 AND left_qty>0)
    UPDATE token_lots t SET left_qty = t.left_qty - LEAST(t.left_qty, $3::bigint - open.older)
      FROM open WHERE t.id=open.id AND open.older < $3::bigint`, [worldId, hid, qty]);
}

/**
 * Appelé par chaque écriture du monde, sous ses verrous. `move` précise un crédit ou un retrait
 * d'achat : { holding, purchase, credit } ou { holding, purchase, revoke }.
 * Tout autre écart avec le solde écrit devient une dépense ou un lot « donné » : le registre
 * se remet d'aplomb seul et ne peut jamais bloquer une partie.
 */
export async function settleTokens(c, worldId, rows, move = null) {
  const ids = Object.keys(rows).map(Number);
  if (!ids.length) return;
  if (move?.revoke) {
    const taken = await c.query('UPDATE token_lots SET left_qty=left_qty-$2 WHERE purchase_id=$1 AND left_qty>=$2', [move.purchase, move.revoke]);
    if (!taken.rowCount) throw new Error('lot de jetons déjà dépensé');
  }
  const { rows: sums } = await c.query(`SELECT holding_id, sum(left_qty)::bigint AS held FROM token_lots
    WHERE world_id=$1 AND holding_id=ANY($2::bigint[]) AND left_qty>0 GROUP BY holding_id`, [worldId, ids]);
  const held = new Map(sums.map((r) => [r.holding_id, r.held]));
  for (const hid of ids) {
    const credit = move?.holding === hid ? move.credit ?? 0 : 0;
    const target = Number(rows[hid].extra?.empire_tokens ?? 0) - credit;
    const gap = target - (held.get(hid) ?? 0);
    if (gap < 0) await spend(c, worldId, hid, -gap);
    if (gap > 0) await c.query("INSERT INTO token_lots(world_id,holding_id,source,qty,left_qty) VALUES($1,$2,'gift',$3,$3)", [worldId, hid, gap]);
    if (credit) await c.query("INSERT INTO token_lots(world_id,holding_id,source,purchase_id,qty,left_qty) VALUES($1,$2,'purchase',$3,$4,$4)", [worldId, hid, move.purchase, credit]);
  }
}
