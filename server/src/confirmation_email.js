// Le texte et le bouton mènent à la même page. Le jeton n'est consommé qu'après confirmation sur cette page.
export const CONFIRM_HOURS = 24;
export function confirmationEmail(url, map) {
  const href = url.replace(/&/g, '&amp;').replace(/"/g, '&quot;').replace(/</g, '&lt;').replace(/>/g, '&gt;');
  const cid = 'carte-du-monde@empworld.fun';
  const mapRow = map ? `
          <tr><td bgcolor="#1b3a5c"><img src="cid:${cid}" alt="" width="576"
            style="display:block;width:100%;max-width:576px;height:auto;border:0"></td></tr>` : '';
  return {
    subject: 'Confirme ton adresse e-mail pour Empire World',
    text: [
      'EMPIRE WORLD',
      'Confirme ton adresse e-mail',
      'Tu as indiqué cette adresse pour ton compte Empire World. Ouvre le lien puis choisis « Confirmer mon adresse » sur la page qui s’affiche.',
      url,
      `Ce lien est valable ${CONFIRM_HOURS} heures et utilisable une seule fois.`,
      'Si tu n’as pas demandé cette confirmation, tu peux ignorer ce message.',
    ].join('\n\n'),
    html: `<!doctype html>
<html lang="fr" dir="ltr">
<head><meta charset="utf-8"><meta name="viewport" content="width=device-width, initial-scale=1">
<title>Confirme ton adresse e-mail pour Empire World</title></head>
<body style="margin:0;background-color:#122629;color:#f4f5e9;font-family:Arial,Helvetica,sans-serif">
  <table lang="fr" dir="ltr" role="presentation" width="100%" cellspacing="0" cellpadding="0" bgcolor="#122629">
    <tr><td align="center" style="padding:24px 12px">
      <!--[if mso]><table role="presentation" width="576" cellspacing="0" cellpadding="0"><tr><td><![endif]-->
      <table role="presentation" width="100%" cellspacing="0" cellpadding="0" bgcolor="#173338"
        style="max-width:576px;border:1px solid #456569;border-top:4px solid #cef071;border-radius:6px">
        <tr><td style="padding:26px 24px 20px">
          <p style="margin:0 0 22px;color:#cef071;font-size:20px;font-weight:bold;letter-spacing:2px">EMPIRE WORLD</p>
          <h1 style="margin:0 0 14px;color:#f4f5e9;font-size:29px;line-height:1.15">Confirme ton adresse e-mail</h1>
          <p style="margin:0 0 20px;color:#dce8e2;font-size:16px;line-height:1.5">Tu as indiqué cette adresse pour ton compte Empire World. Ouvre le lien, puis valide ton adresse sur la page qui s’affiche.</p>
          <table role="presentation" cellspacing="0" cellpadding="0"><tr><td bgcolor="#cef071"
            style="border-radius:4px;mso-padding-alt:14px 22px">
            <a href="${href}" style="display:inline-block;padding:14px 22px;color:#122629;background-color:#cef071;border-radius:4px;font-size:16px;line-height:20px;font-weight:bold;text-decoration:none">Confirmer mon adresse</a>
          </td></tr></table>
          <p style="margin:14px 0 0;color:#c2d0cc;font-size:15px;line-height:1.5">Ce lien est valable <strong>${CONFIRM_HOURS} heures</strong> et utilisable une seule fois.</p>
        </td></tr>${mapRow}
        <tr><td style="padding:18px 24px 22px">
          <p style="margin:0 0 6px;color:#dce8e2;font-size:14px;line-height:1.5">Si le bouton ne s’ouvre pas, copie ce lien dans ton navigateur.</p>
          <p style="margin:0 0 14px;word-break:break-all;overflow-wrap:anywhere;font-size:14px;line-height:1.5"><a href="${href}" style="color:#cef071">${href}</a></p>
          <p style="margin:0;color:#c2d0cc;font-size:14px;line-height:1.5">Si tu n’as pas demandé cette confirmation, tu peux ignorer ce message.</p>
        </td></tr>
      </table>
      <!--[if mso]></td></tr></table><![endif]-->
    </td></tr>
  </table>
</body></html>`,
    attachments: map ? [{ filename: 'carte-empire-world.png', content: map, contentType: 'image/png', cid, contentDisposition: 'inline' }] : [],
  };
}
