// Usage : node scripts/send-promotion.js <id du compte> <sujet> <fichier texte>
import fs from 'node:fs/promises';
import { loadConfig } from '../src/config.js';
import { createPool } from '../src/db.js';
import { mailTransport, sendPromotion } from '../src/mail.js';
const [id, subject, file] = process.argv.slice(2);
if (!/^\d+$/.test(id || '') || !subject || !file)
  throw Error('Indique le compte, le sujet et le fichier texte.');
const config = loadConfig(),
  transport = mailTransport(config);
if (!transport) throw Error('Le transport SMTP doit être configuré.');
const pool = createPool(config.databaseUrl, 1);
try {
  const sent = await sendPromotion(
    { pool },
    config,
    transport,
    Number(id),
    subject,
    await fs.readFile(file, 'utf8'),
  );
  console.log(sent ? 'Offre remise au relais.' : 'Compte non abonné ou adresse non confirmée.');
} finally {
  await pool.end();
  transport.close?.();
}
