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

// Une seule lecture MVCC pour la période UTC, les totaux et la page.
// Le curseur comprend l'heure et la séquence pour les règlements simultanés.
export async function transactions(pool, worldId, holdingId, filters) {
  const { mode, flow, days, cursorMs, cursorSeq } = filters;
  const { rows } = await pool.query(`
    WITH midnight AS (SELECT (extract(epoch FROM
        (date_trunc('day', statement_timestamp() AT TIME ZONE 'UTC') AT TIME ZONE 'UTC')) * 1000)::bigint AS ms),
    period AS MATERIALIZED (
      SELECT e.* FROM cash_entries e, midnight m
      WHERE world_id=$1 AND holding_id=$2
        AND at_ms >= m.ms - (CASE WHEN $3::int=-1 THEN 1 ELSE $3-1 END)*86400000::bigint
        AND at_ms < m.ms + (CASE WHEN $3=-1 THEN 0 ELSE 1 END)*86400000::bigint
        AND ($4='all' OR mode=$4 OR ($4='auto' AND mode='away'))
    ), page AS (
      SELECT seq,at_ms,mode,reason,source,net,before_cents,after_cents,details FROM period
      WHERE ($5='all' OR ($5='in' AND net>0) OR ($5='out' AND net<0))
        AND ($6::bigint IS NULL OR (at_ms,seq)<($6::bigint,$7::bigint))
      ORDER BY at_ms DESC,seq DESC LIMIT 51
    )
    SELECT COALESCE(sum(net) FILTER(WHERE net>0),0)::bigint AS income,
      COALESCE(sum(net) FILTER(WHERE net<0),0)::bigint AS expenses,
      least((SELECT (extract(epoch FROM journal_since)*1000)::bigint FROM holdings WHERE world_id=$1 AND id=$2),
            (SELECT min(at_ms) FROM cash_entries WHERE world_id=$1 AND holding_id=$2)) AS since_ms,
      (SELECT COALESCE(jsonb_agg(p ORDER BY at_ms DESC,seq DESC),'[]'::jsonb) FROM page p) AS entries
    FROM period`, [worldId, holdingId, days, mode, flow, cursorMs, cursorSeq]);
  const result = rows[0];
  result.more = result.entries.length > 50;
  if (result.more) result.entries.pop();
  return result;
}
