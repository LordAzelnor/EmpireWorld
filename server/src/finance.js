// Les jours sans écriture reprennent la clôture précédente. Un seul snapshot SQL,
// même si un achat se valide pendant la lecture du rapport.
export async function cashHistory(pool, worldId, holdingId) {
  const { rows } = await pool.query(`
    WITH bounds AS (
      SELECT (statement_timestamp() AT TIME ZONE 'UTC')::date AS today, min(day) AS first_day
      FROM daily_cash WHERE world_id=$1 AND holding_id=$2
    )
    SELECT b.first_day::text AS since, d.day::text,
           CASE WHEN s.day=d.day THEN s.opening_cents ELSE s.closing_cents END AS opening_cents,
           CASE WHEN d.day=b.today THEN h.cash_cents ELSE s.closing_cents END AS cents
    FROM bounds b
    JOIN holdings h ON h.world_id=$1 AND h.id=$2 AND h.founded
    CROSS JOIN generate_series(0,89) n
    CROSS JOIN LATERAL (SELECT b.today - n AS day) d
    CROSS JOIN LATERAL (
      SELECT day, opening_cents, closing_cents FROM daily_cash
      WHERE world_id=$1 AND holding_id=$2 AND day<=d.day ORDER BY day DESC LIMIT 1
    ) s
    ORDER BY d.day`, [worldId, holdingId]);
  return { since: rows[0]?.since ?? null, points: rows.map(({day, opening_cents, cents}) => ({day, opening_cents, cents})) };
}
