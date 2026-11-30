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
	again.pressed.connect(func() -> void: _open(url))
	box.add_child(again)
	var back := Button.new()
	back.text = "Revenir au jeu"
	back.pressed.connect(func() -> void: _cancelled = true)
	box.add_child(back)
	_open(url)
	while not _cancelled and is_inside_tree():
		await get_tree().create_timer(1.0).timeout
		if OS.has_feature("web") and bool(JavaScriptBridge.eval("document.getElementById('empire-account-form')?.expired === true",true)):
			return {"error":"Formulaire expiré. Ouvre-le à nouveau."}
		if _cancelled or not is_inside_tree():
			break
		var r := await remote.net.request(HTTPClient.METHOD_POST, "/v1/account/poll", {"poll":session.json.poll})
		if int(r.status) == 401:
			return {"error":"Formulaire expiré. Ouvre-le à nouveau."}
		if bool(r.json.get("done", false)):
			return r.json
	return {}

func _open(url: String) -> void:
	if not OS.has_feature("web"):
		OS.shell_open(url)
		return
	JavaScriptBridge.eval("""
		(() => {
			document.getElementById('empire-account-form')?.dispose?.();
			const f=document.createElement('iframe');
			f.id='empire-account-form'; f.title='Mon compte Empire World';
			f.src=%s; f.referrerPolicy='no-referrer';
			Object.assign(f.style,{position:'fixed',inset:'0',width:'100%%',height:'100%%',border:'0',zIndex:'2147483647',background:'#122629'});
			const fullscreen=document.fullscreenElement;
			if (fullscreen instanceof HTMLCanvasElement) {
				document.body.appendChild(f);
				document.exitFullscreen().catch(()=>{});
			} else {
				(fullscreen || document.body).appendChild(f);
			}
			const vv=window.visualViewport;
			const fit=()=>{if(vv) Object.assign(f.style,{inset:'auto',left:vv.offsetLeft+'px',top:vv.offsetTop+'px',width:vv.width+'px',height:vv.height+'px'});};
			vv?.addEventListener('resize',fit); vv?.addEventListener('scroll',fit); fit();
			const receive=e=>{if(e.source===f.contentWindow && e.origin===new URL(f.src).origin && e.data?.empireFormExpired) f.expired=true;};
			window.addEventListener('message',receive);
			f.dispose=()=>{window.removeEventListener('message',receive);vv?.removeEventListener('resize',fit); vv?.removeEventListener('scroll',fit);f.remove();};
			f.focus();
		})()
	""" % JSON.stringify(url), true)

func _exit_tree() -> void:
	if OS.has_feature("web"):
		JavaScriptBridge.eval("document.getElementById('empire-account-form')?.dispose?.();", true)
