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
const AVATAR_NAMES = ["Lynx des braises", "Cerf de jade", "Chouette saphir", "Renard des dunes", "Bélier d’or", "Corbeau à la perle", "Méduse-lanterne", "Ours de l’aurore", "Tortue opaline", "Pangolin de minuit", "Phénix écarlate", "Chauve-souris d’améthyste", "Mante émeraude", "Abeille alchimiste", "Lièvre lunaire", "Serpent des abysses", "Sanglier des cendres", "Hippocampe corail", "Scarabée de bronze", "Panthère des étoiles", "Panda des fougères", "Papillon de lune", "Grenouille de jade", "Bison des montagnes", "Loutre à la perle", "Forge ardente", "Casque des profondeurs", "Oiseau mécanique", "Cadran solaire", "Télescope céleste", "Fiole du dragon", "Automate de cuivre", "Miroir irisé", "Nef de laiton", "Turbine azur", "Enclume de feu", "Clé du lapidaire", "Grimoire ailé", "Boussole du large", "Lanterne de givre", "Astrolabe cobalt", "Grue mécanique", "Sablier des glaces", "Rubis taillé", "Drone-scarabée", "Théière de jade", "Diapason de cristal", "Caméra à bobines", "Bathysphère turquoise", "Jumelles de velours", "Cartographe du ciel", "Gardienne du foyer", "Golem au tournesol", "Plongeur des abysses", "Esprit d’améthyste", "Sage des champignons", "Ancien de la forêt", "Prêtresse solaire", "Troll des laves", "Mystique des neiges", "Masque des ramures", "Masque du bouffon", "Masque de jade", "Masque aux fissures d’or", "Masque au bec d’or", "Esprit de l’orage", "Lion de la garde", "Farfadet des flammes", "Dryade orchidée", "Gobelin de la forge", "Esprit de la carpe", "Nomade des sables", "Gargouille d’azur", "Voyante du croissant", "Esprit de bougie", "Phare des tempêtes", "Île suspendue", "Caldeira rouge", "Grotte de cristal", "Temple des sables", "Tournesol d’ambre", "Sommet boréal", "Fleur carnivore", "Pont des érables", "Atoll de corail", "Galaxie spirale", "Éclipse double", "Comète ardente", "Planète aux anneaux", "Nova bleue", "Orage du large", "Ammonite d’ambre", "Vague du couchant", "Orchidée nocturne", "Cactus du crépuscule", "Citadelle écarlate", "Cascade de jade", "Forêt de champignons", "Arche glaciaire", "Feuille d’automne"];
function avatarPicker(parent, original = null) {
  let value = original || null;
  el('label', 'Avatar de profil', parent, { for: 'avatar' });
  const grid = el('div', '', parent, { class: 'avatars', id: 'avatar', role: 'group', 'aria-label': 'Avatar de profil' });
  const err = el('small', '', parent, { class: 'error', id: 'avatar-error', role: 'alert' });
  const cells = AVATAR_NAMES.map((name, i) => {
    const b = el('button', null, grid, { type: 'button', class: 'avatar', 'aria-label': name, title: name });
    b.style.backgroundPosition = -(i % 10) * 56 + 'px ' + -Math.floor(i / 10) * 56 + 'px';
    b.onclick = () => {
      value = value === i + 1 ? null : i + 1;
      paint();
    };
    return b;
  });
  function paint() {
    cells.forEach((b, i) => {
      b.setAttribute('aria-pressed', String(value === i + 1));
      b.classList.toggle('on', value === i + 1);
    });
    err.textContent = '';
  }
  paint();
  return () => value;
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
  const avatar = avatarPicker(f);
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
        avatar: avatar(),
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
        bad_avatar: f.querySelector('#avatar'),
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
        key === 'email' && input.value.trim().toLowerCase() !== (original || '').toLowerCase()
          ? 'Lien demandé pour la nouvelle adresse.' : 'Modification enregistrée.';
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
  if (account.pending_email) el('p', 'Adresse e-mail à confirmer · ' + account.pending_email, content);
  if (!gate && !account.blocked) {
    editText('username', 'Pseudo', account.username);
    companyInput = editText('company', 'Nom de la compagnie', account.company_name);
    const f = el('form', null, content);
    const avatar = avatarPicker(f, account.avatar);
    submit(f, 'Enregistrer l’avatar', async () => {
      account = await update('avatar', avatar());
      notice.textContent = 'Avatar enregistré.';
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
function backToGame(label = 'Retour au jeu') {
  el('a', label, content, {href:'/jeu/'});
}
function requestEmail(reset) {
  title.textContent = reset ? 'Mot de passe oublié ?' : 'Recevoir un nouveau lien';
  content.replaceChildren();
  const f = el('form', null, content);
  const input = field(f, 'address', 'Adresse e-mail du compte', 'email', {required:'', autocomplete:'email'});
  submit(f, reset ? 'Envoyer le lien de réinitialisation' : 'Recevoir un nouveau lien', async () => {
    await api('email/' + (reset ? 'forgot' : 'resend'), {email:input.value});
    complete('Si cette adresse est associée à un compte éligible, un e-mail va arriver. Attends une minute avant un nouvel envoi.');
    backToGame('Retour à la connexion');
  });
  backToGame();
}
async function start() {
  if (action === 'forgot') return requestEmail(true);
  if (action === 'reset') {
    title.textContent = 'Choisir un nouveau mot de passe';
    const f = el('form', null, content);
    const attrs = {required:'', minlength:8, maxlength:200, autocomplete:'new-password'};
    const next = field(f, 'new', 'Nouveau mot de passe (8 caractères minimum)', 'password', attrs);
    const repeat = field(f, 'repeat', 'Confirmer le mot de passe', 'password', attrs);
    submit(f, 'Enregistrer le mot de passe', async () => {
      if (next.value !== repeat.value) return report(repeat, 'Les mots de passe ne correspondent pas.');
      await api('email/reset', {token:launch,password:next.value});
      complete('Mot de passe modifié. Connecte-toi avec ton nouveau mot de passe.');
      backToGame('Retour à la connexion');
    });
    button(content,'Recevoir un nouveau lien',() => requestEmail(true));
    backToGame();
    return;
  }
  if (action === 'confirm' || action === 'unsubscribe') {
    const label = action === 'confirm' ? 'Confirmer mon adresse' : 'Me désinscrire des offres';
    title.textContent = label;
    button(content, label, async () => {
      try {
        await api('email/' + action, {token:launch});
        complete(action === 'confirm' ? 'Adresse confirmée. Tu peux reprendre ta partie.' : 'Désinscription enregistrée.');
      } catch (e) {
        if (!['invalid_link','already_confirmed'].includes(e.code)) throw e;
        complete(e.code === 'already_confirmed' ? 'Cette adresse est déjà confirmée.' : 'Ce lien est invalide ou expiré.');
        if (action === 'confirm' && e.code === 'invalid_link') button(content,'Recevoir un nouveau lien',() => requestEmail(false),true);
      }
      backToGame();
    }, true);
    backToGame();
    return;
  }
  const view = await api('account/form');
  mode = view.mode;
  account = view.account;
  if (mode === 'register') register();
  else renderAccount();
}
start().catch((e) => (notice.textContent = e.message));
