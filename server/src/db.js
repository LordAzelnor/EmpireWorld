import pg from 'pg';

// bigint -> nombre JavaScript : les montants (centimes) et quantités du jeu restent très en deçà de 2^53.
pg.types.setTypeParser(20, (v) => Number(v));
pg.types.setTypeParser(1700, (v) => Number(v));

export function createPool(url, max = 10) {
  return new pg.Pool({ connectionString: url, max, idleTimeoutMillis: 30000 });
}

/** Exécute `fn(client)` dans une transaction ; annule en cas d'erreur. */
export async function tx(pool, fn) {
  const client = await pool.connect();
  try {
    await client.query('BEGIN');
    const out = await fn(client);
    await client.query('COMMIT');
    return out;
  } catch (e) {
    try { await client.query('ROLLBACK'); } catch { /* connexion déjà perdue */ }
    throw e;
  } finally {
    client.release();
  }
}
