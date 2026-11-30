'use strict';
const content = document.querySelector('#content'),
  title = document.querySelector('h1'),
  notice = document.querySelector('#notice');
const launch = location.hash.slice(1),
  action = new URLSearchParams(location.search).get('action');
history.replaceState(null, '', location.pathname + location.search);
let account, mode;
const offers = 'Je souhaite recevoir par e-mail les offres et promotions d’Empire World.';
function el(tag, text, parent, attrs = {}) {
  const node = document.createElement(tag);
  if (text != null) node.textContent = text;
  for (const [key, val] of Object.entries(attrs)) node.setAttribute(key, val);
  parent.append(node);
  return node;
}
async function api(path, data) {
  const r = await fetch('/v1/' + path, {
    method: data === undefined ? 'GET' : 'POST',
    cache: 'no-store',
    credentials: 'omit',
    headers: {
      'Content-Type': 'application/json',
      ...(launch && path.startsWith('account/form') ? { Authorization: 'Bearer ' + launch } : {}),
    },
    body: data === undefined ? undefined : JSON.stringify(data),
  });
  const json = await r.json();
  if (!r.ok && json.error === 'form_expired' && window.parent !== window)
    window.parent.postMessage({ empireFormExpired: true }, '*');
  if (!r.ok)
    throw Object.assign(new Error(json.message || 'Réessaie dans un instant.'), { code: json.error });
  return json;
}
function button(parent, label, fn, primary = false) {
  const b = el('button', label, parent, { type: 'button' });
  if (primary) b.className = 'primary';
  b.onclick = async () => {
    b.disabled = true;
    try {
      await fn();
    } catch (e) {
      notice.textContent = e.message;
    } finally {
      b.disabled = false;
    }
  };
  return b;
}
function field(form, key, label, type = 'text', options = {}) {
  el('label', label, form, { for: key });
  const input = el('input', null, form, {
    id: key,
    type,
    autocomplete: 'off',
    enterkeyhint: 'next',
    ...options,
  });
  const err = el('small', '', form, { id: key + '-error', class: 'error', role: 'alert' });
  input.setAttribute('aria-describedby', err.id);
  input.addEventListener('input', () => {
    err.textContent = '';
    input.removeAttribute('aria-invalid');
  });
  return input;
}
function report(input, msg) {
  input.setAttribute('aria-invalid', 'true');
  document.getElementById(input.id + '-error').textContent = msg;
  input.focus();
}
function initials(name) {
  return (
    name
      .trim()
      .split(/\s+/u)
      .slice(0, 2)
      .map((w) => Array.from(w)[0] || '')
      .join('')
      .toUpperCase() || 'EW'
  );
}
function logoPicker(parent, company, original = '') {
  let value = original,
    generation = 0;
  el('label', 'Logo de la compagnie', parent, { for: 'logo' });
  const preview = el('div', '', parent, { class: 'preview', 'aria-label': 'Aperçu du logo' });
  const input = el('input', null, parent, { type: 'file', id: 'logo', accept: 'image/png,image/jpeg' });
  const err = el('small', '', parent, { class: 'error', id: 'logo-error', role: 'alert' });
  input.setAttribute('aria-describedby', 'logo-error');
  function paint() {
    preview.replaceChildren();
    if (value)
      el('img', null, preview, { alt: 'Logo de la compagnie', src: 'data:image/png;base64,' + value });
    else preview.textContent = initials(company.value);
  }
  company.addEventListener('input', paint);
  paint();
  input.onchange = async () => {
    const f = input.files[0],
      seq = ++generation;
    if (!f) return;
    input.dataset.loading = 'true';
    try {
      if (f.size > 4 * 1024 * 1024 || !['image/png', 'image/jpeg'].includes(f.type)) throw Error();
      const url = URL.createObjectURL(f);
      const img = new Image();
      try {
        img.src = url;
        await img.decode();
        if (seq !== generation) return;
        const side = Math.min(img.naturalWidth, img.naturalHeight),
          canvas = document.createElement('canvas');
        canvas.width = canvas.height = 128;
        canvas
          .getContext('2d')
          .drawImage(
            img,
            (img.naturalWidth - side) / 2,
            (img.naturalHeight - side) / 2,
            side,
            side,
            0,
            0,
            128,
            128,
          );
        value = canvas.toDataURL('image/png').split(',')[1];
        err.textContent = '';
        paint();
      } finally {
        URL.revokeObjectURL(url);
      }
    } catch {
      if (seq === generation) {
        err.textContent =
          'Import impossible. Choisis une image PNG ou JPEG de moins de 4 Mo. Le logo précédent est conservé.';
        input.value = '';
      }
    } finally {
      if (seq === generation) delete input.dataset.loading;
    }
  };
  button(parent, 'Retirer le logo', () => {
    generation++;
    delete input.dataset.loading;
    value = '';
    input.value = '';
    err.textContent = '';
    paint();
  });
  return () => {
    if (input.dataset.loading) throw Error('Attends la fin de l’import de l’image.');
    return value;
  };
}
function submit(form, label, fn) {
  const actions = el('div', null, form, { class: 'actions' }),
    b = el('button', label, actions, { type: 'submit', class: 'primary' });
  form.addEventListener('keydown', (ev) => {
    if (ev.key !== 'Enter' || ev.isComposing || ev.target.tagName !== 'INPUT') return;
    const inputs = [...form.querySelectorAll('input:not([type=file]):not([type=checkbox])')],
      i = inputs.indexOf(ev.target);
    if (i >= 0 && i + 1 < inputs.length) {
      ev.preventDefault();
      inputs[i + 1].focus();
    }
  });
  form.onsubmit = async (ev) => {
    ev.preventDefault();
    if (b.disabled) return;
    b.disabled = true;
    notice.textContent = '';
    try {
      await fn();
    } catch (e) {
      notice.textContent = e.message;
    } finally {
      b.disabled = false;
    }
  };
}
function checkbox(parent, id, label, checked) {
  const l = el('label', '', parent);
  const box = el('input', null, l, { type: 'checkbox', id });
  box.checked = checked;
  l.append(document.createTextNode(label));
  return box;
}
async function policy(parent) {
  const d = el('details', null, parent);
  el('summary', 'Politique de confidentialité', d);
  for (const [label, text] of (await api('privacy')).sections) {
    el('h2', label, d);
    el('p', text, d);
  }
  el('a', 'Exercer ses droits auprès de la CNIL', d, {
    href: 'https://www.cnil.fr/fr/plaintes',
    target: '_blank',
    rel: 'noreferrer',
  });
}
async function finish(logout = false) {
  await api('account/form/finish', { logout });
  complete(logout ? 'Déconnexion effectuée.' : 'Tu peux revenir dans le jeu.');
}
function complete(message) {
  document.querySelector('.close-registration')?.remove();
  content.replaceChildren();
  notice.textContent = message;
  title.textContent = 'Empire World';
}
function register() {
  title.textContent = 'Créer un compte';
  const f = el('form', null, content, { class: 'registration' });
  f.noValidate = true;
  const email = field(f, 'email', 'Adresse e-mail privée', 'email', { autocomplete: 'email' });
  el('small', 'Elle sert à confirmer ton compte et à recevoir les e-mails de service.', f);
  const user = field(f, 'username', 'Pseudo du joueur', 'text', { autocomplete: 'username', maxlength: 24 });
  const company = field(f, 'company', 'Nom de la compagnie', 'text', { maxlength: 24 });
  const pass = field(f, 'password', 'Mot de passe', 'password', {
    autocomplete: 'new-password',
    maxlength: 200,
  });
  const repeat = field(f, 'repeat', 'Confirmer le mot de passe', 'password', {
    autocomplete: 'new-password',
    enterkeyhint: 'done',
  });
  const logo = logoPicker(f, company);
  const marketing = checkbox(f, 'marketing', offers, false);
  policy(f).catch((e) => (notice.textContent = e.message));
  submit(f, 'Créer mon compte', async () => {
    if (!email.value.trim() || !email.validity.valid)
      return report(email, 'Indique une adresse e-mail valide.');
    if (pass.value !== repeat.value) return report(repeat, 'Les mots de passe ne correspondent pas.');
    try {
      await api('account/form/register', {
        email: email.value,
        username: user.value.trim(),
        company_name: company.value.trim(),
        password: pass.value,
        logo: logo(),
        marketing: marketing.checked,
        timezone: Intl.DateTimeFormat().resolvedOptions().timeZone,
      });
    } catch (e) {
      const control = {
        bad_email: email,
        email_taken: email,
        bad_username: user,
        username_taken: user,
        bad_company: company,
        bad_password: pass,
        bad_logo: f.querySelector('#logo'),
      }[e.code];
      if (control) return report(control, e.message);
      throw e;
    }
    complete('Compte créé. Reviens dans le jeu pour choisir ton métier.');
  });
  const create = f.querySelector('[type=submit]');
  const embedded = window.parent !== window;
  const back = button(content, 'Retour à la connexion', async () => {
    if (!f.isConnected || create.disabled) return;
    create.disabled = true;
    try {
      await finish();
    } catch (err) {
      if (embedded) window.parent.postMessage({ registrationCancelled: true }, '*');
      else throw err;
    } finally {
      create.disabled = false;
    }
  });
  if (embedded) {
    document.body.classList.add('registration-modal');
    const close = el('button', '×', document.querySelector('header'), {type:'button'});
    close.className = 'close-registration';
    close.setAttribute('aria-label', 'Fermer l’inscription');
    close.onclick = () => back.click();
    window.addEventListener('keydown', ev => {
      if (ev.key === 'Escape' && !ev.isComposing) {
        ev.preventDefault();
        back.click();
      }
    });
    window.addEventListener('message', ev => {
      if (ev.source === window.parent && ev.data?.closeEmpireRegistration) back.click();
    });
    window.parent.postMessage({ registrationReady: true }, '*');
  }
}
function update(key, value, extra = {}) {
  return api('account/form/update', { field: key, value, ...extra });
}
function section(label) {
  const s = el('section', null, content);
  el('h2', label, s);
  return s;
}
function editText(key, label, original, type = 'text') {
  const f = el('form', null, content);
  f.noValidate = true;
  const input = field(f, key, label, type, { value: original || '', enterkeyhint: 'done' });
  submit(f, 'Enregistrer · ' + label, async () => {
    try {
      account = await update(key, input.value);
      if (key === 'company') companyInput.value = account.company_name;
      notice.textContent =
        key === 'email' ? 'Lien demandé pour la nouvelle adresse.' : 'Modification enregistrée.';
      if (key === 'email') renderAccount();
    } catch (e) {
      report(input, e.message);
    }
  });
  return input;
}
let companyInput;
function renderAccount() {
  content.replaceChildren();
  const gate = mode === 'verify';
  title.textContent = gate ? 'Vérification de l’adresse' : 'Compte et confidentialité';
  if (!account.email)
    el(
      'p',
      'Confirme ton adresse e-mail avant le ' + new Date(account.due_ms).toLocaleString('fr') + '.',
      content,
    );
  if (account.email) el('p', 'Adresse confirmée · ' + account.email, content);
  if (account.pending_email) el('p', 'En attente de confirmation · ' + account.pending_email, content);
  if (!gate && !account.blocked) {
    editText('username', 'Pseudo', account.username);
    companyInput = editText('company', 'Nom de la compagnie', account.company_name);
    const f = el('form', null, content);
    const logo = logoPicker(f, companyInput, account.logo);
    submit(f, 'Enregistrer le logo', async () => {
      account = await update('logo', logo());
      notice.textContent = 'Logo enregistré.';
    });
  }
  editText(
    'email',
    account.pending_email ? 'Corriger mon adresse' : 'Adresse e-mail',
    account.pending_email || account.email,
    'email',
  );
  if (account.pending_email)
    button(content, 'Renvoyer le lien', async () => {
      account = await update('resend');
      notice.textContent = 'Un nouveau lien a été demandé.';
    });
  if (!gate && !account.blocked) {
    const f = el('form', null, section('Mot de passe'));
    const old = field(f, 'current', 'Mot de passe actuel', 'password', { autocomplete: 'current-password' }),
      next = field(f, 'new', 'Nouveau mot de passe', 'password', { autocomplete: 'new-password' }),
      repeat = field(f, 'again', 'Confirmer le nouveau mot de passe', 'password', {
        autocomplete: 'new-password',
        enterkeyhint: 'done',
      });
    submit(f, 'Changer le mot de passe', async () => {
      if (repeat.value !== next.value) return report(repeat, 'Les mots de passe ne correspondent pas.');
      try {
        await update('password', next.value, { current: old.value });
        f.reset();
        notice.textContent = 'Mot de passe modifié.';
      } catch (e) {
        report(e.code === 'current_password' ? old : next, e.message);
      }
    });
  }
  const privacy = section('Confidentialité');
  el(
    'p',
    'Cookies et stockage · Seuls la session, les préférences et la sauvegarde locale sont utilisés. Aucun traceur facultatif.',
    privacy,
  );
  const market = el('form', null, privacy),
    choice = checkbox(market, 'marketing', offers, account.marketing);
  submit(market, 'Enregistrer le choix des promotions', async () => {
    account = await update('marketing', choice.checked);
    notice.textContent = 'Préférence enregistrée.';
  });
  policy(privacy).catch((e) => (notice.textContent = e.message));
  const rights = el('details', null, privacy);
  el('summary', 'Exercer mes droits', rights);
  el('label', 'Précisions sur ta demande (facultatif)', rights, { for: 'details' });
  const details = el('textarea', '', rights, { id: 'details', maxlength: 1500, rows: 2 });
  for (const [key, label] of [
    ['access', 'Demander l’accès'],
    ['rectification', 'Demander une rectification'],
    ['erasure', 'Demander l’effacement'],
  ])
    button(rights, label, async () => {
      const r = await api('account/form/rights', { kind: key, details: details.value });
      notice.textContent = 'Demande enregistrée sous la référence ' + r.reference + '.';
    });
  button(content, gate ? 'Continuer vers le jeu' : 'Revenir au jeu', () => finish(), true);
  if (gate) button(content, 'Se déconnecter', () => finish(true));
}
async function start() {
  if (action === 'confirm' || action === 'unsubscribe') {
    const label = action === 'confirm' ? 'Confirmer mon adresse' : 'Me désinscrire des offres';
    title.textContent = label;
    button(
      content,
      label,
      async () => {
        await api('email/' + action, { token: launch });
        complete(
          action === 'confirm'
            ? 'Adresse confirmée. Tu peux revenir dans le jeu.'
            : 'Désinscription enregistrée.',
        );
      },
      true,
    );
    return;
  }
  const view = await api('account/form');
  mode = view.mode;
  account = view.account;
  if (mode === 'register') register();
  else renderAccount();
}
start().catch((e) => (notice.textContent = e.message));
