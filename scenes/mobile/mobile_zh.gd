extends RefCounted
## Presentation-only zh-CN terminology. Never translate role keys, spell IDs,
## preset indices or any string used by the encounter's judgement logic.

const MODULE_NAMES = [
	"P2 光暴 (光之失控)", "P3 一运 · 时间压缩", "P3 二运 · 大天启",
	"P4 一运 · 光暗龙诗", "P4 二运 · 时间结晶", "P5 潘多拉", "P2 一运 · 钻石星尘"
]
const EN_MODULE_NAMES = ["P2 Light Rampant", "P3 Ultimate Relativity", "P3 Sextuple Apocalypse",
	"P4 Darklit Dragonsong", "P4 Crystallize Time", "P5 Pandora", "P2 Diamond Dust"]
const FONT_PATH = "res://assets/common/fonts/fru-cjk/FRU-CJK-UI.otf"
const ROLE_NAMES = {"t1": "MT", "t2": "ST", "h1": "H1", "h2": "H2",
	"m1": "D1", "m2": "D2", "r1": "D3", "r2": "D4"}
const TERMS = {
	"Settings": "设置", "Restart": "重开", "Pause": "暂停", "Resume": "继续",
	"Cancel": "取消", "Apply": "应用", "Apply & restart": "应用并重开",
	"View": "复位", "Auto": "Auto", "Spectate / AI-controlled practice": "自动演示 / AI代跑",
	"Practice settings": "绝伊甸练习设置",
	"Mechanic": "机制选择", "Role & party": "角色与小队", "Strategy": "打法配置",
	"Touch & display": "触控与显示", "Waymarks": "场地标点", "Keyboard": "键鼠与手柄",
	"Practice module": "练习机制", "Player role": "练习位置", "Starting point": "起始机制",
	"Starting Point": "起始机制", "Debuff assignment": "状态点名", "Debuff": "状态点名",
	"Strategy / priority": "打法 / 优先级", "Auto-marker strategy": "死亡轮回分摊",
	"Darklit stack": "真夜舞蹈分摊", "Apocalypse swap": "天启换位",
	"Positioning": "站位打法", "Positions": "站位打法", "E/W Prio": "左右优先级",
	"Apoc Spread": "天启分散法", "Akh Morn": "死亡轮回", "Darkest Dance": "真夜舞蹈",
	"Diamond Dust": "钻石星尘",
	"Light Rampant": "光暴（光之失控）", "Ultimate Relativity": "时间压缩·绝",
	"Sextuple Apocalypse": "大天启（启示）", "Darklit Dragonsong": "光与暗的龙诗",
	"Crystallize Time": "时间结晶", "Pandora": "潘多拉·米特隆",
	"Fulgent Blade": "光尘之剑（地火）", "Paradise Regained": "复乐园（线塔）",
	"Polarizing Strikes": "星灵之剑（挡枪）",
	"Tower Strategy": "踩塔打法", "MMW Towers": "MMW 塔",
	"Tank 1": "MT", "Tank 2": "ST", "Healer 1": "H1", "Healer 2": "H2",
	"Melee 1": "D1", "Melee 2": "D2", "Ranged 1": "D3", "Ranged 2": "D4",
	"FULL PARTY": "小队", "Party List": "小队列表", "You": "自己", "Debuffs": "自身状态",
	"NAUR (E/W Puddles)": "NAUR（东西放圈）", "LPDU (N/S Puddles)": "LPDU（南北放圈）",
	"Elemental (E/W)": "Elemental（东西）", "Mana (NE/SW)": "Mana（东北/西南）",
	"MMW (Hexagram)": "mmw(六芒星)",
	"NAUR Lineup": "NAUR 排队法", "LPDU Lineup": "LPDU 排队法", "Grey-9 Lineup": "灰9式",
	"NAUR (E/W)": "NAUR（东西）", "LPDU (NW/SE)": "LPDU（西北/东南）",
	"MUR (LP)": "MUR（小队分组）", "HangingRabbit": "上吊兔子式",
	"Mami (EU)": "Mami（欧服）", "Vertical (JP)": "竖排法（日服）",
	"Freepoc (Static)": "Freepoc（固定站位）", "Permaswap": "固定换位法",
	"Random": "随机", "Short Fire (10s)": "短火（10秒）", "Med Fire (20s)": "中火（20秒）",
	"Long Fire (30s)": "长火（30秒）", "Aero/Red": "红风", "Ice/Red": "红冰",
	"Eruption/Blue": "蓝喷发", "Ice/Blue": "蓝冰", "Unholy/Blue": "蓝分摊",
	"Water/Blue": "蓝水", "Force Puddles": "强制点名泥圈", "Hide Bots": "隐藏AI队友",
	"Random Red": "随机红", "Random Blue": "随机蓝",
	"Hide Bots during Exawaves": "地火期间隐藏AI队友", "Spectate Mode": "自动演示",
	"Force Tether": "强制点名连线", "Force Spirit": "强制点名碎灵一击",
	"T1 Bait": "MT引导暗夜舞蹈", "Force Swap": "强制换位", "Aeros Plant": "红风击退前不动",
	"Y Knockback": "Y字击退", "Share": "分摊", "T1 Solo": "MT单吃", "T2 Solo": "ST单吃",
	"7-1 (T1)": "7-1（MT单吃）", "7-1 (T2)": "7-1（ST单吃）", "4-4": "4-4 分摊",
	"Forces LR Tethers to be targetted on player.": "强制光暴连线点名自己。",
	"Forces Sprit Taker (Jump) to target player.": "强制碎灵一击（超级跳）点名自己。",
	"Forces Spirit Taker (Jump) to target the player.": "强制碎灵一击（超级跳）点名自己。",
	"T1 will bait Darkest Dance.": "MT负责引导暗夜舞蹈。",
	"Forces Player to swap (if applicable).": "适用时强制自己换位。",
	"Aero's do not move until after knockback.": "红风玩家在击退前保持原地。",
	"Sprint": "疾跑", "Anti-KB": "防击退", "Dash": "前冲步", "Jump": "跳跃",
	"Arm's Length": "防击退", "Intervene": "突进",
	"WATCH BOSS HP": "注意BOSS血量",
	"Joystick size": "摇杆大小", "Joystick inward offset": "摇杆向内偏移",
	"Action button size": "技能按钮大小", "Control opacity": "触控透明度",
	"Camera sensitivity": "滑动视角灵敏度", "Invert touch vertical axis": "反转触控纵轴",
	"Reset touch layout": "恢复默认触控布局", "Mouse sensitivity": "鼠标灵敏度",
	"Controller horizontal": "手柄横轴灵敏度", "Controller vertical": "手柄纵轴灵敏度",
	"Invert controller vertical axis": "反转手柄纵轴", "Party list order": "小队列表排序",
	"Default party order": "恢复默认小队排序", "Up": "上移", "Down": "下移",
	"Clear all waymarks": "清除全部标点", "Press physical key…": "请按下实体按键…",
	"ab1_sprint": "疾跑", "ab2_arms": "防击退", "ab3_dash": "前冲步",
	"reset": "重开", "move_ui": "调整界面",
	"Choose a module. Switching modules always starts a new encounter. Use Auto in the main HUD for spectate mode.": "选择练习机制，切换机制会直接开始新一轮。主界面 Auto 可开启自动演示。",
	"Role changes take effect after restart. Party list order updates immediately.": "角色位置在重开后生效，小队显示顺序立即生效。",
	"Current module only. Most strategy/debuff changes require Apply & restart; Hide Bots updates immediately.": "下方为当前机制的独立打法。打法、状态点名通常重开后生效；隐藏AI队友立即生效。",
	"Touch controls use independent mobile settings. Tap − / + to adjust.": "以下仅影响移动端，点击 − / + 调整。",
	"External keyboard / controller options. Tap a key binding and press a physical key.": "外接键鼠 / 手柄设置。点击按键项后按下实体键。",
	"Waymark commands act immediately. Place closes this menu and discards unapplied settings; tap the ground after choosing a marker.": "标点操作立即生效。放置标点会关闭菜单并取消未应用的设置，然后点击场地放置。",
}

# Cast-bar names and common failure-report skill labels. Never used as IDs.
const SPELLS = {
	"Mirror Image": "镜中显影", "Diamond Dust": "钻石星尘",
	"Axe Kick": "阔斧回旋踢", "Scythe Kick": "镰形回旋踢",
	"Frigid Stone": "冰石", "Frigid Needle": "米字冰花", "Icicle Impact": "冰圈",
	"Sinbound Holy": "罪壤神圣", "Sinbound Holy Overlap": "罪壤神圣（分摊重叠）",
	"Sinbound Holy (H1)": "罪壤神圣（H1）", "Sinbound Holy (H2)": "罪壤神圣（H2）",
	"Persistent Puddle": "黑泥", "Redress": "换装", "Shining Armor": "闪光护甲",
	"Twin Stillness": "静寂的双剑技", "Twin Silence": "闲寂的双剑技",
	"Twin Stillness (first)": "静寂的双剑技（第一刀）", "Twin Stillness (second)": "静寂的双剑技（第二刀）",
	"Twin Silence (first)": "闲寂的双剑技（第一刀）", "Twin Silence (second)": "闲寂的双剑技（第二刀）",
	"Hallowed Ray": "神圣光线", "Missed Hallowed Ray": "神圣光线（漏分摊）",
	"Light Rampant": "光之失控", "Ultimate Relativity": "时间压缩·绝",
	"Apocalypse": "启示", "Sextuple Apocalypse": "大天启", "Darklit Dragonsong": "光与暗的龙诗",
	"Crystallize Time": "时间结晶", "Fulgent Blade": "光尘之剑",
	"Paradise Regained": "复乐园", "Polarizing Strikes": "星灵之剑",
	"Polarizing Paths": "光暗直线分摊", "Wings of Dark and Light": "光与暗的孤翼",
	"Akh Morn": "死亡轮回", "Spirit Taker": "碎灵一击", "Hallowed Wings": "神圣之翼",
	"Somber Dance": "真夜舞蹈", "Darkest Dance": "暗夜舞蹈",
	"Spell-in-Waiting-Refrain": "延迟咏唱·递进", "Dark Water III": "黑暗狂水",
	"Dark Eruption": "暗炎喷发", "Shockwave Pulsar": "脉冲星震波",
	"Shell Crusher": "破盾一击", "Speed": "限速", "Sinbound Meltdown": "罪熔毁",
	"Sinbound Meltdown (Laser)": "罪熔毁（沙漏射线）",
	"The House of Light": "光之海啸", "The Path of Light": "光之波动",
	"Dark Fire III": "黑暗爆炎", "Dark Blizzard III": "黑暗冰封",
	"Unholy Darkness": "黑暗神圣", "Shadoweye": "暗影之眼",
	"Maelstrom (Hourglass AoE)": "巨漩涡（沙漏）", "Dragon Soak": "圣龙气息（撞龙）",
	"Lightsteeped": "过剩光", "Magic Vuln": "魔法易伤",
	"Magic Vulnerability": "魔法易伤", "Chains of Everlasting Light": "无尽光之锁",
	"Curse of Everlasting Light": "无尽光的咒缚", "The Weight of Light": "光之重压（小光）",
	"Dark Aero III": "黑暗暴风（红风）", "Return": "回返", "Quietus": "终末",
	"Wyrmclaw": "龙爪（红）", "Wyrmfang": "龙牙（蓝）", "Stunned.": "眩晕",
	"High Jump Target": "跳跃点名",
	"Banish III Divided (Spread AoE)": "放逐（分散）", "Banish III Shared (Pairs AoE)": "放逐（双人分摊）",
	"Ahk Rhai": "圣龙吐息", "Akh Morn (Dark)": "死亡轮回（暗）", "Akh Morn (Light)": "死亡轮回（光）",
	"Dark Blizzard III (Donut)": "黑暗冰封（月环）", "Dark Eruption (Spread)": "暗炎喷发（分散）",
	"Darkest Dance (Oracle Jump)": "暗夜舞蹈（跳跃）", "House of Light (Protean)": "光之海啸（扇形）",
	"Light Orb AoE": "光球爆炸", "Powerful Light (LP Soaks)": "强光（小队分摊）",
	"Shell Crusher (Party Stack)": "破盾一击（全队分摊）", "Spirit Taker (Oracle Jump)": "碎灵一击（跳跃）",
	"Spirit Taker (Spread)": "碎灵一击（分散）", "Unholy Darkness (Group Stack)": "黑暗神圣（分摊）",
	"Path of Darkness": "暗属性直线", "Path of Darkness (Echo)": "暗属性直线（回响）",
	"Path of Light": "光属性直线", "Path of Light (Echo)": "光属性直线（回响）",
	"Wings of Dark and Light (Cleave)": "光与暗的孤翼（半场刀）",
	"Wings of Dark and Light (Far Tank Buster)": "光与暗的孤翼（远线死刑）",
	"Wings of Dark and Light (Near Tank Buster)": "光与暗的孤翼（近线死刑）",
}

static func enabled() -> bool:
	return (OS.get_name() == "Android" or OS.get_cmdline_user_args().has("--mobile-ui")) and not english_build()

static func english_build() -> bool:
	return OS.has_feature("fru_english") or OS.get_cmdline_user_args().has("--english-ui")

static func ui(english: String, chinese: String) -> String:
	return safe_punctuation(chinese) if enabled() else english

static func module_name(index: int) -> String:
	return MODULE_NAMES[index] if enabled() else EN_MODULE_NAMES[index]

static func text(english: String) -> String:
	return safe_punctuation(TERMS.get(english, english)) if enabled() else english

static func bundled_font() -> FontFile:
	if not enabled():
		return null
	if not ResourceLoader.exists(FONT_PATH):
		push_error("Missing bundled CJK font. Run tools/prepare_chinese_font.sh before building.")
		return null
	var font := load(FONT_PATH) as FontFile
	# Test and production use exactly the bundled glyphs, not OEM font files.
	if font != null and font.allow_system_fallback:
		font.allow_system_fallback = false
	return font

static func use_font(control: Control) -> void:
	var font := bundled_font()
	if font == null:
		return
	# LabelSettings takes precedence over the theme. Copy it per label so
	# the original shared style (outline, size etc.) and desktop stay intact.
	if control is Label:
		var label: Label = control
		if label.label_settings != null and label.label_settings.font != font:
			var local_settings := label.label_settings.duplicate() as LabelSettings
			local_settings.font = font
			label.label_settings = local_settings
	if control.get_theme_font("font") != font:
		control.add_theme_font_override("font", font)

static func use_tooltip_font(control: Control) -> void:
	var font := bundled_font()
	if font != null:
		var tooltip_theme := control.theme.duplicate() as Theme if control.theme != null else Theme.new()
		tooltip_theme.default_font = font
		tooltip_theme.set_font("font", "TooltipLabel", font)
		control.theme = tooltip_theme

static func safe_punctuation(value: String) -> String:
	# Android's fallback CJK font sometimes lacks the full-width forms,
	# notably U+FF08/FF09. Preserve Han glyphs; fold the full-width ASCII
	# block to the equivalent ASCII characters at the display boundary.
	var result := ""
	for i in range(value.length()):
		var code := value.unicode_at(i)
		if code >= 0xFF01 and code <= 0xFF5E:
			result += String.chr(code - 0xFEE0)
		elif code == 0x3000:
			result += " "
		else:
			result += value[i]
	return result

static func role(key: String) -> String:
	return ROLE_NAMES.get(key.to_lower(), key.to_upper()) if enabled() else key.to_upper()

static func cast_name(english: String) -> String:
	return safe_punctuation(SPELLS.get(english, text(english))) if enabled() else english

static func debuff_name(english: String) -> String:
	if not enabled():
		return english
	var value := english.strip_edges()
	if value.begins_with("Spell-in-Waiting: "):
		return "延迟咏唱: " + cast_name(value.trim_prefix("Spell-in-Waiting: "))
	return cast_name(value)

static func state(on: bool) -> String:
	return ui("On", "开启") if on else ui("Off", "关闭")

static func actor(raw: String) -> String:
	var result := raw.replace(" (Bot)", " (AI)").replace(" (Player)", " (自己)")
	for english in ["Tank 1", "Tank 2", "Healer 1", "Healer 2", "Melee 1", "Melee 2", "Ranged 1", "Ranged 2"]:
		result = result.replace(english, text(english))
	return result

static func fail(raw: String) -> String:
	if not enabled():
		return raw
	match raw:
		"Too many players soaked tower.":
			return "踩塔人数过多。"
		"Not enough players soaked tower.":
			return "踩塔人数不足。"
		"Light Rampant Chain Broke.":
			return "光暴连线断裂。"
	if raw.begins_with("Not enough targets hit by "):
		return "中招人数不足: " + cast_name(raw.trim_prefix("Not enough targets hit by ").trim_suffix("."))
	if raw.begins_with("Multiple targets were hit by "):
		return "多人被命中: " + cast_name(raw.trim_prefix("Multiple targets were hit by ").trim_suffix("."))
	if raw.begins_with("Fragment of Fate was hit by "):
		return "碎片受到攻击: " + cast_name(raw.trim_prefix("Fragment of Fate was hit by ").trim_suffix("."))
	if " was hit by " in raw:
		var parts := raw.split(" was hit by ", true, 1)
		return actor(parts[0]) + " 被 " + cast_name(parts[1].trim_suffix(".")) + " 命中。"
	if " looked at " in raw and raw.ends_with("'s Gaze."):
		var parts := raw.split(" looked at ", true, 1)
		return actor(parts[0]) + " 直视了 " + actor(parts[1].trim_suffix("'s Gaze.")) + " 的眼睛。"
	var result := actor(raw)
	for pair in [
		[" got too many stacks of Lightsteeped.", " 过剩光层数过多。"],
		[" got too many stacks.", " 状态层数过多。"],
		[" hit deathwall.", " 撞场边死亡。"],
		[" was closest to Hallowed Wings (non-tank)", " 非T职业距离神圣之翼最近。"],
		[" failed Hallowed Wings (2 stacks of Magic Vuln)", " 神圣之翼处理失败（两层魔法易伤）。"],
		[" failed to cleanse their debuff.", " 未消除状态。"]
	]:
		result = result.replace(pair[0], pair[1])
	return safe_punctuation(result)
