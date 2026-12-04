class_name AccountPortal
extends CanvasLayer
## Même formulaire accessible dans le canvas Web et dans le navigateur de l'appareil natif.
## Le navigateur ne reçoit qu'une autorisation éphémère limitée au formulaire.
var _cancelled := false

func run(remote: RemoteAuthority, mode: String) -> Dictionary:
	layer = 120
	var session := await remote.net.request(HTTPClient.METHOD_POST, "/v1/account/forms", {"mode":mode}, remote.token)
	if int(session.status) != 200:
		return {"error": str(session.json.get("message", "Formulaire indisponible. Vérifie ta connexion."))}
	var url := remote.base_url + "/v1/account/ui/#" + str(session.json.launch)
	var modal := mode == "register" and OS.has_feature("web")
	if not modal:
		_add_fallback(url)
	_open(url, modal)
	while not _cancelled and is_inside_tree():
		await get_tree().create_timer(1.0).timeout
		if OS.has_feature("web"):
			match JavaScriptBridge.eval("document.getElementById('empire-account-form')?.dataset.state", true):
				"expired":
					return {"error":"Formulaire expiré. Ouvre-le à nouveau."}
				"cancelled":
					return {}
		if _cancelled or not is_inside_tree():
			break
		var r := await remote.net.request(HTTPClient.METHOD_POST, "/v1/account/poll", {"poll":session.json.poll})
		if int(r.status) == 401:
			return {"error":"Formulaire expiré. Ouvre-le à nouveau."}
		if bool(r.json.get("done", false)):
			return r.json
	return {}

func _add_fallback(url: String) -> void:
	var cover := ColorRect.new()
	cover.color = UiTheme.NAVY_DARK
	cover.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(cover)
	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	cover.add_child(center)
	var box := VBoxContainer.new()
	center.add_child(box)
	box.add_child(UiTheme.a_label("Mon compte Empire World", 36, UiTheme.GOLD))
	var again := Button.new()
	again.text = "Ouvrir le formulaire"
	again.pressed.connect(func() -> void: _open(url, false))
	box.add_child(again)
	var back := Button.new()
	back.text = "Revenir au jeu"
	back.pressed.connect(func() -> void: _cancelled = true)
	box.add_child(back)

func _open(url: String, modal: bool) -> void:
	if not OS.has_feature("web"):
		OS.shell_open(url)
		return
	JavaScriptBridge.eval("""
		(() => {
			document.getElementById('empire-account-form')?.dispose?.();
			const isRegistration = %s;
			const frame = document.createElement('iframe');
			frame.id = 'empire-account-form';
			frame.title = isRegistration ? 'Créer un compte' : 'Mon compte Empire World';
			frame.src = %s;
			frame.referrerPolicy = 'no-referrer';
			Object.assign(frame.style, {display:'block', width:'100%%', height:'100%%', border:'0', background:'#122629'});
			const viewport = window.visualViewport;
			const dialog = isRegistration ? document.createElement('dialog') : null;
			const container = dialog || frame;
			let backdropStyle;
			if (dialog) {
				dialog.id = 'empire-registration';
				dialog.setAttribute('aria-label', frame.title);
				Object.assign(dialog.style, {padding:'0', border:'1px solid #7095ac', borderRadius:'8px', boxSizing:'border-box',
					background:'#1a3e62', maxWidth:'none', maxHeight:'none', overflow:'hidden', margin:'0'});
				backdropStyle = document.createElement('style');
				backdropStyle.textContent = '#empire-registration::backdrop {background:rgba(9,24,40,.73)}';
				document.head.appendChild(backdropStyle);
				dialog.appendChild(frame);
				const requestClose = () => {
					if (frame.dataset.state === 'ready') frame.contentWindow.postMessage({closeEmpireRegistration:true}, new URL(frame.src).origin);
					else frame.dataset.state = 'cancelled';
				};
				dialog.addEventListener('cancel', e => { e.preventDefault(); requestClose(); });
				dialog.addEventListener('click', e => { if (e.target === dialog) requestClose(); });
			}
			Object.assign(container.style, {position:'fixed', inset:'auto', zIndex:'2147483647'});
			const fullscreen = document.fullscreenElement;
			const host = fullscreen && !(fullscreen instanceof HTMLCanvasElement) ? fullscreen : document.body;
			host.appendChild(container);
			if (dialog) dialog.showModal();
			else if (fullscreen instanceof HTMLCanvasElement) document.exitFullscreen().catch(()=>{});
			const fit = () => {
				const width = viewport?.width ?? innerWidth, height = viewport?.height ?? innerHeight;
				const w = dialog ? Math.min(700, width - 16) : width;
				const h = dialog ? Math.min(800, height - 16) : height;
				Object.assign(container.style, {width:w+'px', height:h+'px',
					left:((viewport?.offsetLeft || 0) + (width-w)/2)+'px', top:((viewport?.offsetTop || 0) + (height-h)/2)+'px'});
			};
			viewport?.addEventListener('resize',fit); viewport?.addEventListener('scroll',fit);
			window.addEventListener('resize',fit); fit();
			const receive = e => {
				if (e.source !== frame.contentWindow || e.origin !== new URL(frame.src).origin) return;
				if (e.data?.empireFormExpired) frame.dataset.state = 'expired';
				if (dialog && e.data?.registrationReady && frame.dataset.state !== 'cancelled') frame.dataset.state = 'ready';
				if (dialog && e.data?.registrationCancelled) frame.dataset.state = 'cancelled';
			};
			window.addEventListener('message', receive);
			frame.dispose = () => {
				window.removeEventListener('message',receive); window.removeEventListener('resize',fit);
				viewport?.removeEventListener('resize',fit); viewport?.removeEventListener('scroll',fit);
				dialog?.close(); container.remove(); backdropStyle?.remove();
			};
			frame.focus();
		})()
	""" % [JSON.stringify(modal), JSON.stringify(url)], true)

func _exit_tree() -> void:
	if OS.has_feature("web"):
		JavaScriptBridge.eval("document.getElementById('empire-account-form')?.dispose?.();", true)
