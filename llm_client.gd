extends Node
class_name LLMClient

const PROVIDER_URLS: Dictionary = {
	"openrouter": "https://openrouter.ai/api/v1/chat/completions",
	"groq": "https://api.groq.com/openai/v1/chat/completions",
}

var _last_request_msec: int = 0


static func sanitize_key(raw: String) -> String:
	var k: String = raw.strip_edges()
	if k.begins_with("Sk-"):
		k = "sk-" + k.substr(3)
	return k


static func get_endpoint(api_cfg: Dictionary) -> String:
	var prov: String = str(api_cfg.get("provider", "openrouter"))
	if prov == "custom":
		var custom_url: String = str(api_cfg.get("base_url", "")).strip_edges()
		if not custom_url.is_empty():
			return custom_url
	return str(PROVIDER_URLS.get(prov, PROVIDER_URLS["openrouter"]))


func check_openrouter_key(raw_key: String) -> Dictionary:
	var key: String = sanitize_key(raw_key)
	if key.is_empty():
		return {"ok": false, "error": "Ключ пустой — вставь API-ключ"}

	var http := HTTPRequest.new()
	http.timeout = 18.0
	add_child(http)
	var headers := PackedStringArray([
		"Authorization: Bearer " + key,
		"Accept: application/json",
	])
	var err: int = http.request("https://openrouter.ai/api/v1/key", headers, HTTPClient.METHOD_GET)
	if err != OK:
		http.queue_free()
		return {"ok": false, "error": "Ошибка создания HTTP-запроса: " + str(err)}

	var res: Array = await http.request_completed
	if is_instance_valid(http):
		http.queue_free()
	if not is_instance_valid(self) or not is_inside_tree():
		return {"ok": false, "error": "Прервано"}

	var result_code: int = int(res[0])
	var http_code: int = int(res[1])
	var body_bytes: PackedByteArray = res[3]
	var body_str: String = body_bytes.get_string_from_utf8()

	if result_code != HTTPRequest.RESULT_SUCCESS:
		return {"ok": false, "error": "Нет связи с OpenRouter (проверь интернет/VPN), код=" + str(result_code)}

	var parsed: Variant = JSON.parse_string(body_str)
	if http_code < 200 or http_code >= 300:
		var msg: String = "HTTP " + str(http_code)
		if parsed is Dictionary:
			var err_obj: Variant = (parsed as Dictionary).get("error", null)
			if err_obj is Dictionary:
				msg = str((err_obj as Dictionary).get("message", msg))
		return {"ok": false, "error": msg}

	var label: String = "OpenRouter Key"
	var free_info: String = "Free Tier"
	if parsed is Dictionary:
		var d: Dictionary = parsed as Dictionary
		var data_val: Variant = d.get("data", d)
		if data_val is Dictionary:
			var info: Dictionary = data_val as Dictionary
			label = str(info.get("label", label))
			var daily: Variant = info.get("free_model_daily_requests", null)
			if daily is Dictionary:
				var dd: Dictionary = daily as Dictionary
				free_info = "осталось %s/%s бесплатных сегодня" % [str(dd.get("remaining", "?")), str(dd.get("limit", "?"))]
	return {"ok": true, "label": label, "info": free_info}


func fetch_openrouter_models(only_free: bool = true) -> Dictionary:
	var http := HTTPRequest.new()
	http.timeout = 22.0
	add_child(http)
	var err: int = http.request("https://openrouter.ai/api/v1/models", PackedStringArray(["Accept: application/json"]), HTTPClient.METHOD_GET)
	if err != OK:
		http.queue_free()
		return {"ok": false, "error": "Ошибка запроса каталога: " + str(err), "models": []}

	var res: Array = await http.request_completed
	if is_instance_valid(http):
		http.queue_free()
	if not is_instance_valid(self) or not is_inside_tree():
		return {"ok": false, "error": "Прервано", "models": []}

	var result_code: int = int(res[0])
	var http_code: int = int(res[1])
	var body_str: String = (res[3] as PackedByteArray).get_string_from_utf8()
	if result_code != HTTPRequest.RESULT_SUCCESS or http_code < 200 or http_code >= 300:
		return {"ok": false, "error": "Не удалось загрузить модели (HTTP %d, net %d)" % [http_code, result_code], "models": []}

	var parsed: Variant = JSON.parse_string(body_str)
	if not (parsed is Dictionary):
		return {"ok": false, "error": "Неверный JSON от OpenRouter", "models": []}

	var raw_list: Variant = (parsed as Dictionary).get("data", [])
	var out: Array = []
	if only_free:
		out.append("openrouter/free")
	if raw_list is Array:
		for item in (raw_list as Array):
			if item is Dictionary:
				var mid: String = str((item as Dictionary).get("id", "")).strip_edges()
				if mid.is_empty():
					continue
				if not only_free or mid.ends_with(":free"):
					if not out.has(mid):
						out.append(mid)
						if out.size() >= 60:
							break
	return {"ok": true, "models": out}


func call_chat(api_cfg: Dictionary, fighter: Dictionary, system_prompt: String, user_prompt: String, max_tokens: int = 220, temperature: float = 0.82) -> Dictionary:
	var raw_key: String = str(fighter.get("custom_key", "")).strip_edges()
	if raw_key.is_empty():
		raw_key = str(api_cfg.get("api_key", ""))
	var key: String = sanitize_key(raw_key)
	if key.is_empty():
		return {"ok": false, "error": "API-ключ не задан! Впиши его в разделе «API и Настройки»."}

	# Pacer to respect free-tier rate limits
	var min_gap: int = maxi(400, int(api_cfg.get("request_delay_ms", 1800)))
	var now: int = Time.get_ticks_msec()
	var wait_ms: int = (_last_request_msec + min_gap) - now
	if wait_ms > 0:
		await get_tree().create_timer(float(wait_ms) / 1000.0).timeout
		if not is_instance_valid(self) or not is_inside_tree():
			return {"ok": false, "error": "Прервано"}
	_last_request_msec = Time.get_ticks_msec()

	var url: String = get_endpoint(api_cfg)
	var model: String = str(fighter.get("model", "")).strip_edges()
	if model.is_empty():
		model = "openrouter/free"

	var payload: Dictionary = {
		"model": model,
		"temperature": temperature,
		"max_tokens": max_tokens,
		"messages": [
			{"role": "system", "content": system_prompt},
			{"role": "user", "content": user_prompt},
		],
	}
	var prov: String = str(api_cfg.get("provider", "openrouter"))
	if prov == "openrouter" and bool(api_cfg.get("use_fallback_router", true)) and model != "openrouter/free":
		payload["models"] = [model, "openrouter/free"]

	var headers := PackedStringArray([
		"Authorization: Bearer " + key,
		"Content-Type: application/json",
	])
	if prov == "openrouter":
		headers.append("HTTP-Referer: https://ai-battleground-3d.godot.app")
		headers.append("X-Title: AI Battleground 3D Godot")

	var http := HTTPRequest.new()
	http.timeout = clampf(float(api_cfg.get("timeout_sec", 25.0)), 8.0, 60.0)
	add_child(http)

	var body_json: String = JSON.stringify(payload)
	var err: int = http.request(url, headers, HTTPClient.METHOD_POST, body_json)
	if err != OK:
		http.queue_free()
		return {"ok": false, "error": "HTTPRequest error: " + str(err)}

	var res: Array = await http.request_completed
	if is_instance_valid(http):
		http.queue_free()
	if not is_instance_valid(self) or not is_inside_tree():
		return {"ok": false, "error": "Прервано"}

	var result_code: int = int(res[0])
	var http_code: int = int(res[1])
	var body_str: String = (res[3] as PackedByteArray).get_string_from_utf8()

	if result_code != HTTPRequest.RESULT_SUCCESS:
		return {"ok": false, "error": "Сетевая ошибка (код %d). Проверь интернет/VPN." % result_code}

	var parsed: Variant = JSON.parse_string(body_str)
	if http_code < 200 or http_code >= 300:
		var msg: String = "HTTP " + str(http_code)
		if parsed is Dictionary:
			var err_v: Variant = (parsed as Dictionary).get("error", null)
			if err_v is Dictionary:
				msg = str((err_v as Dictionary).get("message", msg))
		return {"ok": false, "error": msg}

	if parsed is Dictionary:
		var choices: Variant = (parsed as Dictionary).get("choices", [])
		if choices is Array and (choices as Array).size() > 0:
			var c0: Variant = (choices as Array)[0]
			if c0 is Dictionary:
				var msg_v: Variant = (c0 as Dictionary).get("message", {})
				if msg_v is Dictionary:
					var text: String = str((msg_v as Dictionary).get("content", "")).strip_edges()
					if not text.is_empty():
						return {
							"ok": true,
							"text": text,
							"used_model": str((parsed as Dictionary).get("model", model)),
						}

	return {"ok": false, "error": "Пустой ответ от модели"}


static func parse_action_json(raw_text: String, legal_actions: Array, fallback_action: String = "") -> Dictionary:
	var text: String = raw_text.strip_edges()
	var safe_default: String = fallback_action
	if safe_default.is_empty():
		safe_default = str(legal_actions[0]) if legal_actions.size() > 0 else "wait"

	# Strip markdown fences
	var cleaned: String = text
	if cleaned.begins_with("```"):
		var first_nl: int = cleaned.find("\n")
		if first_nl != -1:
			cleaned = cleaned.substr(first_nl + 1)
		if cleaned.ends_with("```"):
			cleaned = cleaned.substr(0, cleaned.length() - 3)
		cleaned = cleaned.strip_edges()

	var obj: Dictionary = {}
	var p1: Variant = JSON.parse_string(cleaned)
	if p1 is Dictionary:
		obj = p1 as Dictionary
	else:
		var s: int = text.find("{")
		var e: int = text.rfind("}")
		if s != -1 and e > s:
			var slice: String = text.substr(s, e - s + 1)
			var p2: Variant = JSON.parse_string(slice)
			if p2 is Dictionary:
				obj = p2 as Dictionary

	if not obj.is_empty():
		var act: String = str(obj.get("action", "")).strip_edges().to_lower()
		if legal_actions.size() > 0 and not legal_actions.has(act):
			var matched: String = ""
			for la in legal_actions:
				var las: String = str(la)
				if act.find(las) != -1 or las.find(act) != -1:
					matched = las
					break
			act = matched if not matched.is_empty() else safe_default
		return {
			"action": act,
			"target": str(obj.get("target", "")).strip_edges(),
			"item": str(obj.get("item", "")).strip_edges().to_lower(),
			"thought": str(obj.get("thought", "")).replace("\n", " ").strip_edges().left(120),
			"talk": str(obj.get("talk", "")).replace("\n", " ").strip_edges().left(100),
			"message": str(obj.get("message", obj.get("diplomacy", ""))).replace("\n", " ").strip_edges().left(110),
		}

	# Tier 3 fallback: keyword match
	var lower: String = text.to_lower()
	var kw_action: String = safe_default
	for la in legal_actions:
		var las: String = str(la)
		if lower.find(las) != -1:
			kw_action = las
			break
	return {
		"action": kw_action,
		"target": "",
		"item": "",
		"thought": "Извлечено из свободного текста ИИ",
		"talk": text.replace("{", "").replace("}", "").replace("\"", "").replace("\n", " ").strip_edges().left(85),
		"message": "",
	}
