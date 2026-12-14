extends RefCounted
class_name I18N

# C4 (phase 13): minimal translation layer. The interface strings that phase 13
# adds (menus, alerts, result screen, selection panel, settings) are registered
# here with English + Arabic; every caller reads I18N.t() so a single toggle
# switches the language at runtime. Strings that existed before phase 13 stay
# as-is for now - migrating them is a mechanical follow-up that must not be
# mixed with gameplay work.

const LANGUAGES := ["en", "ar"]

static var lang := "en"

const STRINGS := {
        # main HUD / status
        "hud_title": {"en": "MEDIEVAL RTS", "ar": "المملكة الوسطى RTS"},
        "pause": {"en": "Pause", "ar": "إيقاف"},
        "resume": {"en": "Resume", "ar": "استئناف"},
        "restart": {"en": "Restart", "ar": "إعادة"},
        "menu": {"en": "Menu", "ar": "القائمة"},
        "settings": {"en": "Settings", "ar": "الإعدادات"},
        "worker_btn": {"en": "Worker (50 Food)", "ar": "عامل (50 غذاء)"},
        "scout_btn": {"en": "Scout (40 Food)", "ar": "كشّاف (40 غذاء)"},
        "select_idle": {"en": "Select Idle Units", "ar": "اختيار الوحدات الخاملة"},
        "economy_cat": {"en": "Economy & Population", "ar": "الاقتصاد والسكان"},
        "military_cat": {"en": "Military & War", "ar": "الجيش والحرب"},
        "science_cat": {"en": "Science & Technology", "ar": "العلوم والتقنية"},
        "enemy_on": {"en": "Enemy: ON", "ar": "العدو: مفعّل"},
        "enemy_off": {"en": "Enemy: OFF", "ar": "العدو: متوقف"},
        "difficulty": {"en": "Difficulty", "ar": "الصعوبة"},
        "auto_attack_on": {"en": "Auto-Attack: ON", "ar": "الهجوم الذاتي: مفعّل"},
        "auto_attack_off": {"en": "Auto-Attack: OFF", "ar": "الهجوم الذاتي: متوقف"},
        "fog_on": {"en": "Fog: ON", "ar": "الضباب: مفعّل"},
        "fog_off": {"en": "Fog: OFF", "ar": "الضباب: متوقف"},
        # drag-select toggle (HUD button)
        "drag_select_on": {"en": "Drag Select: ON", "ar": "التحديد بالسحب: مفعّل"},
        "drag_select_off": {"en": "Drag Select: OFF", "ar": "التحديد بالسحب: متوقف"},
        "drag_select_enabled_msg": {"en": "Drag select ON: drag empty ground to box-select your units (mouse and touch).", "ar": "التحديد بالسحب مفعّل: اسحب فوق الأرض الفارغة لتحديد وحداتك بمستطيل (ماوس ولمس)."},
        "drag_select_disabled_msg": {"en": "Drag select OFF: dragging empty ground pans the camera.", "ar": "التحديد بالسحب متوقف: سحب الأرض الفارغة يحرّك الكاميرا."},
        # defend position (HUD army command)
        "defend_zone_btn": {"en": "Defend Position", "ar": "الدفاع عن الموقع"},
        "defend_zone_tap": {"en": "Defend Position: TAP MAP", "ar": "الدفاع عن الموقع: اختر المكان"},
        "defend_zone_active": {"en": "Defend Position: ACTIVE", "ar": "الدفاع عن الموقع: نشط"},
        "defend_zone_mode_busy": {"en": "Another placement mode is active - finish or cancel it first.", "ar": "وضع تحديد آخر نشط - أنهِه أو ألغِه أولاً."},
        "defend_zone_need_units": {"en": "Defend Position needs at least one selected combat unit.", "ar": "يتطلب الدفاع عن الموقع اختيار وحدة قتالية واحدة على الأقل."},
        "defend_zone_tap_msg": {"en": "Defend Position: tap the map to place the square defensive zone.", "ar": "الدفاع عن الموقع: المس الخريطة لوضع منطقة الدفاع المربعة."},
        "defend_zone_issued": {"en": "Defend Position active: %d units hold the square and will engage enemies inside it.", "ar": "الدفاع عن الموقع نشط: %d وحدة تحرس المربع وستهاجم كل عدو يدخله."},
        "defend_zone_cancelled": {"en": "Defend Position cancelled: units released.", "ar": "تم إلغاء الدفاع عن الموقع: الوحدات حرة الآن."},
        "defend_zone_cancelled_manual": {"en": "A new unit order cancelled Defend Position.", "ar": "أمر وحدة جديد ألغى الدفاع عن الموقع."},
        "defend_zone_all_dead": {"en": "Defend Position ended: every defender has fallen.", "ar": "انتهى الدفاع عن الموقع: سقط كل المدافعين."},
        "defend_zone_regrouped": {"en": "Defenders reorganized into a fresh square formation.", "ar": "أعاد المدافعون تشكّلهم في مربع جديد متوازن."},
        # protect building (HUD army command)
        "protect_building_btn": {"en": "Protect Building", "ar": "احمِ المبنى"},
        "protect_building_tap": {"en": "Protect Building: TAP BUILDING", "ar": "حماية المبنى: اختر مبنى"},
        "protect_building_active": {"en": "Protect Building: ACTIVE", "ar": "حماية المبنى: نشطة"},
        "protect_building_mode_busy": {"en": "Another placement mode is active - finish or cancel it first.", "ar": "وضع تحديد آخر نشط - أنهِه أو ألغِه أولاً."},
        "protect_building_need_units": {"en": "Protect Building needs at least one selected combat unit.", "ar": "تتطلب حماية المبنى اختيار وحدة قتالية واحدة على الأقل."},
        "protect_building_tap_msg": {"en": "Protect Building: tap one of your buildings to surround it with a guard zone.", "ar": "حماية المبنى: المس أحد مبانيك لتحويطه بمنطقة حراسة."},
        "protect_building_no_building": {"en": "Protect Building: tap one of your own buildings.", "ar": "حماية المبنى: المس أحد مبانيك أنت."},
        "protect_building_tap_cancelled": {"en": "Protect Building placement cancelled.", "ar": "أُلغي وضع حماية المبنى."},
        "protect_building_issued": {"en": "Protect Building active: %d units guard the %s and will engage enemies inside its zone.", "ar": "حماية المبنى نشطة: %d وحدة تحرس %s وستهاجم كل عدو يدخل منطقته."},
        "protect_building_cancelled": {"en": "Protect Building cancelled: guards released.", "ar": "تم إلغاء حماية المبنى: الحراس أحرار الآن."},
        "protect_building_cancelled_manual": {"en": "A new unit order cancelled Protect Building.", "ar": "أمر وحدة جديد ألغى حماية المبنى."},
        "protect_building_destroyed": {"en": "The protected building has fallen: the surviving guards return to your control.", "ar": "سقط المبنى المحمي: عاد الحراس الناجون إلى سيطرتك."},
        "protect_building_all_dead": {"en": "Protect Building ended: every guard has fallen.", "ar": "انتهت حماية المبنى: سقط كل الحراس."},
        "protect_building_regrouped": {"en": "The guards reorganized around the building.", "ar": "أعاد الحراس تنظيمهم حول المبنى."},
        "patrol_btn": {"en": "Patrol", "ar": "دورية"},
        "patrol_tap_a": {"en": "Patrol: TAP POINT A", "ar": "الدورية: اختر النقطة A"},
        "patrol_tap_b": {"en": "Patrol: TAP POINT B", "ar": "الدورية: اختر النقطة B"},
        "patrol_active": {"en": "Patrol: ACTIVE", "ar": "الدورية: نشطة"},
        "patrol_mode_busy": {"en": "Another placement mode is active - finish or cancel it first.", "ar": "وضع تحديد آخر نشط - أنهِه أو ألغِه أولاً."},
        "patrol_need_units": {"en": "Patrol needs at least one selected combat unit.", "ar": "تتطلب الدورية اختيار وحدة قتالية واحدة على الأقل."},
        "patrol_tap_msg": {"en": "Patrol: tap the map to set Point A of the route.", "ar": "الدورية: المس الخريطة لتحديد النقطة A من المسار."},
        "patrol_point_b_msg": {"en": "Point A set - tap the map to set Point B and start the patrol.", "ar": "تم تحديد النقطة A - المس الخريطة لتحديد النقطة B وبدء الدورية."},
        "patrol_points_too_close": {"en": "The two patrol points must be farther apart.", "ar": "يجب أن تكون نقطتا الدورية متباعدتين أكثر."},
        "patrol_config_cancelled": {"en": "Patrol placement cancelled.", "ar": "أُلغي وضع مسار الدورية."},
        "patrol_issued": {"en": "Patrol active: %d units march between the two points and engage enemies only within their engagement radius.", "ar": "الدورية نشطة: %d وحدة تتنقل بين النقطتين وتهاجم الأعداء داخل نطاق الاشتباك فقط."},
        "patrol_cancelled": {"en": "Patrol cancelled: units released.", "ar": "تم إلغاء الدورية: الوحدات حرة الآن."},
        "patrol_cancelled_manual": {"en": "A new unit order cancelled that unit's Patrol route.", "ar": "أمر وحدة جديد ألغى دورية تلك الوحدة."},
        "patrol_all_released": {"en": "Patrol ended: no patroller remains on the route.", "ar": "انتهت الدورية: لم تبقَ أي وحدة على المسار."},
        "cancel_build": {"en": "Cancel Build (60%)", "ar": "إلغاء البناء (60%)"},
        "demolish": {"en": "Demolish (15%)", "ar": "هدم (15%)"},
        "upgrade_tc": {"en": "Upgrade Town Center (L2)", "ar": "ترقية المركز (م2)"},
        "upgrade_building": {"en": "Upgrade Building (L2)", "ar": "ترقية المبنى (م2)"},
        "recall_workers": {"en": "Recall Workers", "ar": "استدعاء العمال"},
        "add_units_off": {"en": "Add Units: OFF", "ar": "إضافة وحدات: لا"},
        "add_units_on": {"en": "Add Units: ON", "ar": "إضافة وحدات: نعم"},
        "hold_position": {"en": "Hold Position", "ar": "ثبّت الموقع"},
        "shield_wall": {"en": "Activate Shield Wall", "ar": "جدار الدروع"},
        "lang_toggle": {"en": "Lang: EN", "ar": "اللغة: عربي"},
        "help_start": {"en": "Tap unit, then tap destination. Drag empty map to pan. Ctrl+1..9 control groups; double-click selects the type; Shift adds to selection.", "ar": "انقر وحدة ثم انقر الوجهة. اسحب الأرض لتحريك الكاميرا. Ctrl+1..9 مجموعات تحكم؛ النقر المزدوج يختار النوع؛ Shift يضيف للتحديد."},
        # start menu (A3)
        "start_title": {"en": "MEDIEVAL RTS", "ar": "المملكة الوسطى RTS"},
        "start_sub": {"en": "Build, muster, conquer. Choose your battle:", "ar": "ابنِ، جمّع، اقتحم. اختر معركتك:"},
        "start_difficulty": {"en": "Enemy difficulty", "ar": "صعوبة العدو"},
        "start_seed": {"en": "Map seed (empty = classic map)", "ar": "بذرة الخريطة (فارغ = الخريطة الكلاسيكية)"},
        "start_daynight": {"en": "Day/night cycle", "ar": "دورة الليل والنهار"},
        "start_btn": {"en": "START BATTLE", "ar": "ابدأ المعركة"},
        # settings (A3)
        "set_volume": {"en": "Master volume", "ar": "الصوت العام"},
        "set_speed": {"en": "Game speed", "ar": "سرعة اللعبة"},
        "set_fog": {"en": "Fog of war", "ar": "ضباب الحرب"},
        "set_daynight": {"en": "Day/night cycle", "ar": "دورة الليل والنهار"},
        "set_close": {"en": "Close", "ar": "إغلاق"},
        # alerts (A5)
        "alert_under_attack": {"en": "Your city is under attack!", "ar": "مدينتك تحت الهجوم!"},
        "alert_wave": {"en": "An enemy army is marching!", "ar": "جيش العدو خرج من قاعدته!"},
        "alert_built": {"en": "Construction complete: %s", "ar": "اكتمل البناء: %s"},
        "alert_upgraded": {"en": "Upgrade complete: %s", "ar": "اكتملت الترقية: %s"},
        "alert_storage_full": {"en": "Storage full - build a Warehouse", "ar": "المخازن ممتلئة - ابنِ مستودعاً"},
        "alert_no_room": {"en": "Not enough room for new units (population)", "ar": "لا سكان كافون للوحدات الجديدة"},
        "alert_general_down": {"en": "A general has fallen!", "ar": "سقط أحد الجنرالات!"},
        # E2 (phase 17): landmark capture alerts
        "alert_landmark_captured": {"en": "%s captured - its bonus is ours!", "ar": "تم الاستيلاء على %s - المكافأة أصبحت لنا!"},
        "alert_landmark_lost": {"en": "We lost the %s to the enemy!", "ar": "فقدنا %s لصالح العدو!"},
        # E9 (phase 20): battle-flow and power-bar alerts
        "alert_wing_left": {"en": "The LEFT flank is collapsing - %s soldiers just fell there!", "ar": "الجناح الأيسر منهار - سقط %s جندي هناك للتو!"},
        "alert_wing_right": {"en": "The RIGHT flank is collapsing - %s soldiers just fell there!", "ar": "الجناح الأيمن منهار - سقط %s جندي هناك للتو!"},
        "alert_wing_center": {"en": "The CENTER is collapsing - %s soldiers just fell there!", "ar": "الوسط منهار - سقط %s جندي هناك للتو!"},
        "alert_volley_sustaining": {"en": "Volley Focus: sustained fire is pouring into the target area.", "ar": "الرشقة المركزة: نيران مستمرة تتدفق على المنطقة المستهدفة."},
        "alert_volley_complete": {"en": "Volley Focus complete: the area is cleared of enemies.", "ar": "اكتملت الرشقة المركزة: تمت إزالة الأعداء من المنطقة."},
        "alert_volley_dissolved": {"en": "Volley Focus dissolved: fewer than 6 soldiers remain.", "ar": "تُركت الرشقة المركزة: بقي أقل من 6 جنود."},
        "alert_rally": {"en": "Rally cry! Nearby troops empowered for %ds", "ar": "صيحة القيادة! تعززت القوات القريبة لمدة %d ثانية"},
        # general leadership (phase 14)
        "alert_general_leads": {"en": "General %s now leads %s!", "ar": "الجنرال %s يقود %s الآن!"},
        "sel_leads": {"en": "Leads", "ar": "يقود"},
        "alert_day": {"en": "Night falls - vision shrinks, ambushes thrive", "ar": "حلّ الليل - تقل الرؤية ويزدهر الكمين"},
        "alert_day2": {"en": "Dawn breaks - vision restored", "ar": "طلع الفجر - عادت الرؤية"},
        # result screen (A1)
        "result_victory": {"en": "VICTORY", "ar": "النصر"},
        "result_defeat": {"en": "DEFEAT", "ar": "الهزيمة"},
        "result_time": {"en": "Battle time", "ar": "زمن المعركة"},
        "result_recruits": {"en": "Soldiers recruited", "ar": "الجنود المجندة"},
        "result_built": {"en": "Buildings erected", "ar": "المباني المنشأة"},
        "result_losses": {"en": "Units lost", "ar": "الوحدات المفقودة"},
        "result_waves": {"en": "Enemy waves", "ar": "موجات العدو"},
        "result_enemy_losses": {"en": "Enemy units lost", "ar": "خسائر العدو"},
        "result_restart": {"en": "RESTART", "ar": "إعادة المعركة"},
        "result_end": {"en": "The Town Center has fallen.", "ar": "سقط مركز المدينة."},
        # selection panel (C3)
        "sel_none": {"en": "Nothing selected", "ar": "لا شيء محدد"},
        "sel_units": {"en": "%d unit(s) selected", "ar": "%d وحدة محددة"},
        "sel_building": {"en": "%s (HP %d/%d)", "ar": "%s (صحة %d/%d)"},
        "sel_upgrading": {"en": "Upgrading...", "ar": "قيد الترقية..."},
        "sel_building_site": {"en": "Under construction (%d%%)", "ar": "قيد البناء (%d%%)"},
        "sel_carrying": {"en": "Carrying %d %s", "ar": "يحمل %d %s"},
        "sel_general": {"en": "General", "ar": "جنرال"},
        "btn_rally": {"en": "Rally! (%ds)", "ar": "صيحة القيادة! (%d ث)"},
        "btn_cancel_upgrade": {"en": "Cancel upgrade", "ar": "إلغاء الترقية"},
        "btn_unload": {"en": "Unload cargo", "ar": "إفراغ الحمل"},
        # formation indicators (C2)
        "tactic_progress": {"en": "%s %d/%d", "ar": "%s %d/%d"},
        # tech tree (B2)
        "tech_title": {"en": "Technology overview", "ar": "نظرة التقنيات"},
        "tech_available": {"en": "Available", "ar": "متاح"},
        "tech_locked": {"en": "Locked (needs Town Center L2)", "ar": "مقفل (يحتاج مركزاً بمستوى 2)"},
        "tech_close": {"en": "Close", "ar": "إغلاق"},
        "tech_hint": {"en": "Select a building and use its action window to buy upgrades.", "ar": "حدد مبنى واستخدم نافذة إجراءاته لشراء الترقيات."},
        # resource names
        "res_wood": {"en": "wood", "ar": "خشب"},
        "res_food": {"en": "food", "ar": "غذاء"},
        "res_gold": {"en": "gold", "ar": "ذهب"},
        "res_stone": {"en": "stone", "ar": "حجر"},
        # save/load (A4)
        "btn_save": {"en": "Save", "ar": "حفظ"},
        "btn_load": {"en": "Load", "ar": "تحميل"},
        "msg_saved": {"en": "Battle saved.", "ar": "حُفظت المعركة."},
        "msg_loaded": {"en": "Battle loaded - orders cleared, state restored.", "ar": "حُمّلت المعركة - مُسحت الأوامر واستعيدت الحالة."},
        "msg_no_save": {"en": "No saved battle found.", "ar": "لا توجد معركة محفوظة."},
        "msg_replay": {"en": "Replaying last battle seed %d", "ar": "إعادة آخر معركة ببذرة %d"},
        # HUD redesign (layout-only): compact top-bar chips, building tabs,
        # the formations entry point and the replay button label.
        "chip_wood": {"en": "Wood", "ar": "الخشب"},
        "chip_food": {"en": "Food", "ar": "الغذاء"},
        "chip_gold": {"en": "Gold", "ar": "الذهب"},
        "chip_stone": {"en": "Stone", "ar": "الحجر"},
        "chip_pop": {"en": "Pop", "ar": "السكان"},
        "chip_selected": {"en": "Selected: %d", "ar": "المُحدد: %d"},
        "chip_enemies": {"en": "Enemies: %d", "ar": "الأعداء: %d"},
        "tab_economy": {"en": "Economy", "ar": "الاقتصاد"},
        "tab_military": {"en": "Military", "ar": "الجيش"},
        "tab_tech": {"en": "Tech", "ar": "التقنية"},
        "formations_btn": {"en": "Formations", "ar": "التشكيلات"},
        "formations_title": {"en": "Formations & tactics", "ar": "التشكيلات والتكتيكات"},
        "no_formations": {"en": "No formation available for the current selection.", "ar": "لا توجد تشكيلة متاحة للتحديد الحالي."},
        "btn_replay": {"en": "Replay", "ar": "الإعادة"},
        "btn_tech": {"en": "Tech", "ar": "التقنية"},
}

static func t(key: String) -> String:
        var entry: Variant = STRINGS.get(key, null)
        if entry == null:
                return key
        var dict: Dictionary = entry
        return str(dict.get(lang, dict.get("en", key)))

static func tf(key: String, args: Array) -> String:
        return t(key) % args

static func toggle_language() -> String:
        lang = "ar" if lang == "en" else "en"
        return lang
