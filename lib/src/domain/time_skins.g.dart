// GENERATED CODE - DO NOT MODIFY BY HAND
// 来源：assets/skins/skins.json
// 重新生成命令：dart run tool/gen_skins.dart

import 'package:flutter/material.dart';

/// 单个时光小组件皮肤的完整色板定义（与 Android 原生 `TimeSkins.g.kt` 同源）。
@immutable
class TimeSkinPalette {
  const TimeSkinPalette({
    required this.bgStart,
    required this.bgEnd,
    required this.border,
    required this.ink,
    required this.ink2,
    required this.accent,
    required this.accentSoft,
    required this.badgeBg,
    required this.badgeText,
    required this.track,
    required this.tape,
  });

  final Color bgStart;
  final Color bgEnd;
  final Color border;
  final Color ink;
  final Color ink2;
  final Color accent;
  final Color accentSoft;
  final Color badgeBg;
  final Color badgeText;
  final Color track;
  final Color tape;
}

/// 单个时光小组件皮肤的声明式元数据。
@immutable
class TimeSkinMeta {
  const TimeSkinMeta({
    required this.id,
    required this.label,
    required this.shortLabel,
    required this.desc,
    required this.scope,
    required this.templates,
    required this.art,
    required this.trainTicket,
    required this.isDynamic,
    required this.translucent,
    required this.photo,
    required this.minSdk,
    required this.previewStart,
    required this.previewEnd,
    this.lightPalette,
    this.darkPalette,
  });

  final String id;
  final String label;
  final String shortLabel;
  final String desc;
  final String scope;
  final List<String> templates;
  final bool art;
  final bool trainTicket;
  final bool isDynamic;
  final bool translucent;
  final bool photo;
  final int minSdk;
  final Color previewStart;
  final Color previewEnd;
  final TimeSkinPalette? lightPalette;
  final TimeSkinPalette? darkPalette;
}

/// 通用氛围皮肤（所有模板均可用）。
const List<String> kGeneralTimeWidgetSkins = [
  'follow_app',
  'paper',
  'rose',
  'matcha',
  'starry',
  'glass',
  'material_you',
  'photo',
];

/// 节日/季节限定皮肤（所有模板均可用，支持按日期自动切换）。
const List<String> kSeasonalTimeWidgetSkins = [
  'season_spring_festival',
  'season_mid_autumn',
  'season_christmas',
  'season_sakura',
];

/// 系统动态取色皮肤（Android 12+ 可用）。
const List<String> kDynamicTimeWidgetSkins = [
  'material_you',
];

/// 相恋时光专属主题皮肤（仅限 `love` 模板使用）。
const List<String> kLoveExclusiveSkins = [
  'love_letter',
  'love_vinyl',
  'love_constellation',
  'love_film',
];

/// 手帐倒数专属主题皮肤（仅限 `journal` 模板使用）。
const List<String> kJournalExclusiveSkins = [
  'journal_calendar',
  'journal_polaroid',
  'journal_chalk',
];

/// 里程碑进度专属主题皮肤（仅限 `milestone` 模板使用）。
const List<String> kMilestoneExclusiveSkins = [
  'milestone_odometer',
  'milestone_sprout',
  'milestone_summit',
  'milestone_stamps',
];

/// 交通票根专属皮肤（仅限 `ticket` 模板使用）。
const List<String> kTicketExclusiveSkins = [
  'ticket_vintage',
  'ticket_modern',
  'ticket_boarding',
  'ticket_cinema',
  'ticket_concert',
  'ticket_metro',
];

/// 采用全幅 Canvas 专属艺术直绘的皮肤集合。
const List<String> kSpecialArtTimeWidgetSkins = [
  'love_letter',
  'love_vinyl',
  'journal_calendar',
  'milestone_odometer',
  'journal_polaroid',
  'journal_chalk',
  'milestone_sprout',
  'milestone_summit',
  'milestone_stamps',
  'love_constellation',
  'love_film',
  'ticket_cinema',
  'ticket_concert',
  'ticket_metro',
];

/// 全部时光小组件皮肤声明表（按 `assets/skins/skins.json` 顺序）。
const List<TimeSkinMeta> kAllTimeSkins = [
  _skinFollowApp,
  _skinPaper,
  _skinRose,
  _skinMatcha,
  _skinStarry,
  _skinGlass,
  _skinMaterialYou,
  _skinPhoto,
  _skinLoveLetter,
  _skinLoveVinyl,
  _skinJournalCalendar,
  _skinMilestoneOdometer,
  _skinTicketVintage,
  _skinTicketModern,
  _skinTicketBoarding,
  _skinJournalPolaroid,
  _skinJournalChalk,
  _skinMilestoneSprout,
  _skinMilestoneSummit,
  _skinMilestoneStamps,
  _skinLoveConstellation,
  _skinLoveFilm,
  _skinTicketCinema,
  _skinTicketConcert,
  _skinTicketMetro,
  _skinSeasonSpringFestival,
  _skinSeasonMidAutumn,
  _skinSeasonChristmas,
  _skinSeasonSakura,
];

/// 按 ID 快速索引皮肤元数据。
const Map<String, TimeSkinMeta> kTimeSkinById = {
  'follow_app': _skinFollowApp,
  'paper': _skinPaper,
  'rose': _skinRose,
  'matcha': _skinMatcha,
  'starry': _skinStarry,
  'glass': _skinGlass,
  'material_you': _skinMaterialYou,
  'photo': _skinPhoto,
  'love_letter': _skinLoveLetter,
  'love_vinyl': _skinLoveVinyl,
  'journal_calendar': _skinJournalCalendar,
  'milestone_odometer': _skinMilestoneOdometer,
  'ticket_vintage': _skinTicketVintage,
  'ticket_modern': _skinTicketModern,
  'ticket_boarding': _skinTicketBoarding,
  'journal_polaroid': _skinJournalPolaroid,
  'journal_chalk': _skinJournalChalk,
  'milestone_sprout': _skinMilestoneSprout,
  'milestone_summit': _skinMilestoneSummit,
  'milestone_stamps': _skinMilestoneStamps,
  'love_constellation': _skinLoveConstellation,
  'love_film': _skinLoveFilm,
  'ticket_cinema': _skinTicketCinema,
  'ticket_concert': _skinTicketConcert,
  'ticket_metro': _skinTicketMetro,
  'season_spring_festival': _skinSeasonSpringFestival,
  'season_mid_autumn': _skinSeasonMidAutumn,
  'season_christmas': _skinSeasonChristmas,
  'season_sakura': _skinSeasonSakura,
};

const TimeSkinMeta _skinFollowApp = TimeSkinMeta(
  id: 'follow_app',
  label: '跟随主题',
  shortLabel: '跟随主题',
  desc: '随应用主题色与深浅变化',
  scope: 'general',
  templates: ['love', 'journal', 'milestone', 'ticket'],
  art: false,
  trainTicket: false,
  isDynamic: true,
  translucent: false,
  photo: false,
  minSdk: 21,
  previewStart: Color(0xFFFAF5EC),
  previewEnd: Color(0xFFA85F29),
);

/// `paper` 皮肤浅色色板常量（供需要编译期 `const` 的绘制组件直接引用）。
const TimeSkinPalette kSkinPaperLightPalette = TimeSkinPalette(
  bgStart: Color(0xFFFFFDF8),
  bgEnd: Color(0xFFF3E8D8),
  border: Color(0xFFE6D8C3),
  ink: Color(0xFF2E2622),
  ink2: Color(0xFF635447),
  accent: Color(0xFF9A5219),
  accentSoft: Color(0xFFF7E5D2),
  badgeBg: Color(0xFF9A5219),
  badgeText: Color(0xFFFFFFFF),
  track: Color(0xFFEADCC8),
  tape: Color(0xD9E7C8A0),
);

/// `paper` 皮肤深色色板常量。
const TimeSkinPalette kSkinPaperDarkPalette = TimeSkinPalette(
  bgStart: Color(0xFF241F1A),
  bgEnd: Color(0xFF1A1613),
  border: Color(0xFF3E342C),
  ink: Color(0xFFF2EAE0),
  ink2: Color(0xFFC4B6A6),
  accent: Color(0xFFEEAA6E),
  accentSoft: Color(0xFF38291D),
  badgeBg: Color(0xFFA85F29),
  badgeText: Color(0xFFFFFFFF),
  track: Color(0x4052453A),
  tape: Color(0x99C49E76),
);

const TimeSkinMeta _skinPaper = TimeSkinMeta(
  id: 'paper',
  label: '经典暖纸',
  shortLabel: '暖纸',
  desc: '暖米纸质手帐风',
  scope: 'general',
  templates: ['love', 'journal', 'milestone', 'ticket'],
  art: false,
  trainTicket: false,
  isDynamic: false,
  translucent: false,
  photo: false,
  minSdk: 21,
  previewStart: Color(0xFFFFFDF8),
  previewEnd: Color(0xFFF3E8D8),
  lightPalette: kSkinPaperLightPalette,
  darkPalette: kSkinPaperDarkPalette,
);

/// `rose` 皮肤浅色色板常量（供需要编译期 `const` 的绘制组件直接引用）。
const TimeSkinPalette kSkinRoseLightPalette = TimeSkinPalette(
  bgStart: Color(0xFFFFF4F2),
  bgEnd: Color(0xFFF8C9C9),
  border: Color(0xFFF1B8B8),
  ink: Color(0xFF451C24),
  ink2: Color(0xFF733A46),
  accent: Color(0xFF942537),
  accentSoft: Color(0x26942537),
  badgeBg: Color(0xFF942537),
  badgeText: Color(0xFFFFFFFF),
  track: Color(0x2E942537),
  tape: Color(0xCCF29DA9),
);

/// `rose` 皮肤深色色板常量。
const TimeSkinPalette kSkinRoseDarkPalette = TimeSkinPalette(
  bgStart: Color(0xFF341C21),
  bgEnd: Color(0xFF231216),
  border: Color(0xFF58323B),
  ink: Color(0xFFFCEFF1),
  ink2: Color(0xFFDFB8C1),
  accent: Color(0xFFF49BAD),
  accentSoft: Color(0x38F49BAD),
  badgeBg: Color(0xFF9E3548),
  badgeText: Color(0xFFFFFFFF),
  track: Color(0x30FFFFFF),
  tape: Color(0x99D8889A),
);

const TimeSkinMeta _skinRose = TimeSkinMeta(
  id: 'rose',
  label: '玫瑰晚霞',
  shortLabel: '晚霞',
  desc: '柔粉暮色暖调',
  scope: 'general',
  templates: ['love', 'journal', 'milestone', 'ticket'],
  art: false,
  trainTicket: false,
  isDynamic: false,
  translucent: false,
  photo: false,
  minSdk: 21,
  previewStart: Color(0xFFFFF4F2),
  previewEnd: Color(0xFFF8C9C9),
  lightPalette: kSkinRoseLightPalette,
  darkPalette: kSkinRoseDarkPalette,
);

/// `matcha` 皮肤浅色色板常量（供需要编译期 `const` 的绘制组件直接引用）。
const TimeSkinPalette kSkinMatchaLightPalette = TimeSkinPalette(
  bgStart: Color(0xFFF4FAF4),
  bgEnd: Color(0xFFD4E7DA),
  border: Color(0xFFC0DBC8),
  ink: Color(0xFF1E3527),
  ink2: Color(0xFF3E5E49),
  accent: Color(0xFF2E6645),
  accentSoft: Color(0x242E6645),
  badgeBg: Color(0xFF2E6645),
  badgeText: Color(0xFFFFFFFF),
  track: Color(0x2E2E6645),
  tape: Color(0xCC9BC4A8),
);

/// `matcha` 皮肤深色色板常量。
const TimeSkinPalette kSkinMatchaDarkPalette = TimeSkinPalette(
  bgStart: Color(0xFF1B2920),
  bgEnd: Color(0xFF131D16),
  border: Color(0xFF304938),
  ink: Color(0xFFECF5EE),
  ink2: Color(0xFFB7CFBC),
  accent: Color(0xFF87CA9C),
  accentSoft: Color(0x3387CA9C),
  badgeBg: Color(0xFF356E4B),
  badgeText: Color(0xFFFFFFFF),
  track: Color(0x30FFFFFF),
  tape: Color(0x9976A885),
);

const TimeSkinMeta _skinMatcha = TimeSkinMeta(
  id: 'matcha',
  label: '抹茶微风',
  shortLabel: '抹茶',
  desc: '清新薄荷茶绿',
  scope: 'general',
  templates: ['love', 'journal', 'milestone', 'ticket'],
  art: false,
  trainTicket: false,
  isDynamic: false,
  translucent: false,
  photo: false,
  minSdk: 21,
  previewStart: Color(0xFFF4FAF4),
  previewEnd: Color(0xFFD4E7DA),
  lightPalette: kSkinMatchaLightPalette,
  darkPalette: kSkinMatchaDarkPalette,
);

/// `starry` 皮肤浅色色板常量（供需要编译期 `const` 的绘制组件直接引用）。
const TimeSkinPalette kSkinStarryLightPalette = TimeSkinPalette(
  bgStart: Color(0xFF162033),
  bgEnd: Color(0xFF2B3B5E),
  border: Color(0xFF384D75),
  ink: Color(0xFFF5F7FC),
  ink2: Color(0xFFC4D1EA),
  accent: Color(0xFFF4BE78),
  accentSoft: Color(0x33F4BE78),
  badgeBg: Color(0xFFF4BE78),
  badgeText: Color(0xFF1A2438),
  track: Color(0x2EFFFFFF),
  tape: Color(0xBB5A73A6),
);

const TimeSkinMeta _skinStarry = TimeSkinMeta(
  id: 'starry',
  label: '星夜深蓝',
  shortLabel: '星夜',
  desc: '静谧午夜星辉',
  scope: 'general',
  templates: ['love', 'journal', 'milestone', 'ticket'],
  art: false,
  trainTicket: false,
  isDynamic: false,
  translucent: false,
  photo: false,
  minSdk: 21,
  previewStart: Color(0xFF162033),
  previewEnd: Color(0xFF2B3B5E),
  lightPalette: kSkinStarryLightPalette,
);

/// `glass` 皮肤浅色色板常量（供需要编译期 `const` 的绘制组件直接引用）。
const TimeSkinPalette kSkinGlassLightPalette = TimeSkinPalette(
  bgStart: Color(0xEAF0F7FC),
  bgEnd: Color(0xDDE0EBF5),
  border: Color(0xF2FFFFFF),
  ink: Color(0xFF1E242D),
  ink2: Color(0xFF414B5B),
  accent: Color(0xFF265572),
  accentSoft: Color(0x24265572),
  badgeBg: Color(0xFF265572),
  badgeText: Color(0xFFFFFFFF),
  track: Color(0x2E265572),
  tape: Color(0xBB82A4BE),
);

/// `glass` 皮肤深色色板常量。
const TimeSkinPalette kSkinGlassDarkPalette = TimeSkinPalette(
  bgStart: Color(0xE61B232E),
  bgEnd: Color(0xDB131A23),
  border: Color(0x40FFFFFF),
  ink: Color(0xFFF2F6FA),
  ink2: Color(0xFFC0CCD8),
  accent: Color(0xFF8CC4EC),
  accentSoft: Color(0x308CC4EC),
  badgeBg: Color(0xFF366D92),
  badgeText: Color(0xFFFFFFFF),
  track: Color(0x33FFFFFF),
  tape: Color(0x996C8CA8),
);

const TimeSkinMeta _skinGlass = TimeSkinMeta(
  id: 'glass',
  label: '通透磨砂',
  shortLabel: '磨砂',
  desc: '半透明雾面玻璃',
  scope: 'general',
  templates: ['love', 'journal', 'milestone', 'ticket'],
  art: false,
  trainTicket: false,
  isDynamic: false,
  translucent: true,
  photo: false,
  minSdk: 21,
  previewStart: Color(0xFFD9E8F5),
  previewEnd: Color(0xFFFFFFFF),
  lightPalette: kSkinGlassLightPalette,
  darkPalette: kSkinGlassDarkPalette,
);

const TimeSkinMeta _skinMaterialYou = TimeSkinMeta(
  id: 'material_you',
  label: '动态取色',
  shortLabel: '动态取色',
  desc: '跟随系统壁纸莫奈配色 (Android 12+)',
  scope: 'dynamic',
  templates: ['love', 'journal', 'milestone', 'ticket'],
  art: false,
  trainTicket: false,
  isDynamic: true,
  translucent: false,
  photo: false,
  minSdk: 31,
  previewStart: Color(0xFFE4ECFA),
  previewEnd: Color(0xFF4A6FA5),
);

/// `photo` 皮肤浅色色板常量（供需要编译期 `const` 的绘制组件直接引用）。
const TimeSkinPalette kSkinPhotoLightPalette = TimeSkinPalette(
  bgStart: Color(0xFF8E5163),
  bgEnd: Color(0xFF2D3250),
  border: Color(0x40FFFFFF),
  ink: Color(0xFFFFFFFF),
  ink2: Color(0xF0FFF8F0),
  accent: Color(0xFFFFD093),
  accentSoft: Color(0x44FFFFFF),
  badgeBg: Color(0x66FFFFFF),
  badgeText: Color(0xFFFFFFFF),
  track: Color(0x44FFFFFF),
  tape: Color(0x99FFEBD0),
);

const TimeSkinMeta _skinPhoto = TimeSkinMeta(
  id: 'photo',
  label: '原图背景',
  shortLabel: '原图',
  desc: '自定义照片与遮罩',
  scope: 'general',
  templates: ['love', 'journal', 'milestone', 'ticket'],
  art: false,
  trainTicket: false,
  isDynamic: false,
  translucent: false,
  photo: true,
  minSdk: 21,
  previewStart: Color(0xFF8E5163),
  previewEnd: Color(0xFF2D3250),
  lightPalette: kSkinPhotoLightPalette,
);

/// `love_letter` 皮肤浅色色板常量（供需要编译期 `const` 的绘制组件直接引用）。
const TimeSkinPalette kSkinLoveLetterLightPalette = TimeSkinPalette(
  bgStart: Color(0xFFFDF8EF),
  bgEnd: Color(0xFFF5E8D4),
  border: Color(0xFFC4564E),
  ink: Color(0xFF34221D),
  ink2: Color(0xFF7E6256),
  accent: Color(0xFFA83832),
  accentSoft: Color(0x24A83832),
  badgeBg: Color(0xFFA83832),
  badgeText: Color(0xFFFFFFFF),
  track: Color(0xFFE0C6BE),
  tape: Color(0xCCC4564E),
);

const TimeSkinMeta _skinLoveLetter = TimeSkinMeta(
  id: 'love_letter',
  label: '情书邮戳',
  shortLabel: '情书邮戳',
  desc: '航空信笺火漆',
  scope: 'exclusive',
  templates: ['love'],
  art: true,
  trainTicket: false,
  isDynamic: false,
  translucent: false,
  photo: false,
  minSdk: 21,
  previewStart: Color(0xFFFDF8EF),
  previewEnd: Color(0xFFB8463E),
  lightPalette: kSkinLoveLetterLightPalette,
);

/// `love_vinyl` 皮肤浅色色板常量（供需要编译期 `const` 的绘制组件直接引用）。
const TimeSkinPalette kSkinLoveVinylLightPalette = TimeSkinPalette(
  bgStart: Color(0xFF4A2226),
  bgEnd: Color(0xFF241418),
  border: Color(0xFF6A3A3E),
  ink: Color(0xFFFFF6F2),
  ink2: Color(0xFFD6B8B4),
  accent: Color(0xFFE8B2A4),
  accentSoft: Color(0x33E8B2A4),
  badgeBg: Color(0xFFA63634),
  badgeText: Color(0xFFFFFFFF),
  track: Color(0x40FFFFFF),
  tape: Color(0x99E8B2A4),
);

const TimeSkinMeta _skinLoveVinyl = TimeSkinMeta(
  id: 'love_vinyl',
  label: '黑胶情歌',
  shortLabel: '黑胶情歌',
  desc: '唱片与播放条',
  scope: 'exclusive',
  templates: ['love'],
  art: true,
  trainTicket: false,
  isDynamic: false,
  translucent: false,
  photo: false,
  minSdk: 21,
  previewStart: Color(0xFF4A2226),
  previewEnd: Color(0xFFE8BA9E),
  lightPalette: kSkinLoveVinylLightPalette,
);

/// `journal_calendar` 皮肤浅色色板常量（供需要编译期 `const` 的绘制组件直接引用）。
const TimeSkinPalette kSkinJournalCalendarLightPalette = TimeSkinPalette(
  bgStart: Color(0xFFFFFDF8),
  bgEnd: Color(0xFFF6EFE2),
  border: Color(0xFFDACEBE),
  ink: Color(0xFF2A201D),
  ink2: Color(0xFF72645A),
  accent: Color(0xFFB83B32),
  accentSoft: Color(0x24B83B32),
  badgeBg: Color(0xFFB83B32),
  badgeText: Color(0xFFFFFFFF),
  track: Color(0x30B83B32),
  tape: Color(0xCCB83B32),
);

const TimeSkinMeta _skinJournalCalendar = TimeSkinMeta(
  id: 'journal_calendar',
  label: '撕页日历',
  shortLabel: '撕页日历',
  desc: '金属双环 · 4×4 内嵌月历',
  scope: 'exclusive',
  templates: ['journal'],
  art: true,
  trainTicket: false,
  isDynamic: false,
  translucent: false,
  photo: false,
  minSdk: 21,
  previewStart: Color(0xFFB83B32),
  previewEnd: Color(0xFFFFFDF7),
  lightPalette: kSkinJournalCalendarLightPalette,
);

/// `milestone_odometer` 皮肤浅色色板常量（供需要编译期 `const` 的绘制组件直接引用）。
const TimeSkinPalette kSkinMilestoneOdometerLightPalette = TimeSkinPalette(
  bgStart: Color(0xFF2C2621),
  bgEnd: Color(0xFF181513),
  border: Color(0xFF5C5248),
  ink: Color(0xFFF5EFE6),
  ink2: Color(0xFF9E9286),
  accent: Color(0xFFE59A4B),
  accentSoft: Color(0x33E59A4B),
  badgeBg: Color(0xFFE59A4B),
  badgeText: Color(0xFF1C1814),
  track: Color(0x4460564C),
  tape: Color(0x99E59A4B),
);

const TimeSkinMeta _skinMilestoneOdometer = TimeSkinMeta(
  id: 'milestone_odometer',
  label: '机械里程',
  shortLabel: '机械里程表',
  desc: '翻页滚轮 · 4×4 百格灯阵',
  scope: 'exclusive',
  templates: ['milestone'],
  art: true,
  trainTicket: false,
  isDynamic: false,
  translucent: false,
  photo: false,
  minSdk: 21,
  previewStart: Color(0xFF24201C),
  previewEnd: Color(0xFFE59A4B),
  lightPalette: kSkinMilestoneOdometerLightPalette,
);

/// `ticket_vintage` 皮肤浅色色板常量（供需要编译期 `const` 的绘制组件直接引用）。
const TimeSkinPalette kSkinTicketVintageLightPalette = TimeSkinPalette(
  bgStart: Color(0xFFFDEFF0),
  bgEnd: Color(0xFFF5D5D6),
  border: Color(0xFFE2B5B6),
  ink: Color(0xFF3B1815),
  ink2: Color(0xFF6E332C),
  accent: Color(0xFFA82820),
  accentSoft: Color(0x26A82820),
  badgeBg: Color(0xFFA82820),
  badgeText: Color(0xFFFFFFFF),
  track: Color(0x30A82820),
  tape: Color(0xCCD98A82),
);

const TimeSkinMeta _skinTicketVintage = TimeSkinMeta(
  id: 'ticket_vintage',
  label: '老式红票',
  shortLabel: '老式红票',
  desc: 'K520 复古红',
  scope: 'exclusive',
  templates: ['ticket'],
  art: false,
  trainTicket: true,
  isDynamic: false,
  translucent: false,
  photo: false,
  minSdk: 21,
  previewStart: Color(0xFFFDEFF0),
  previewEnd: Color(0xFFF5D5D6),
  lightPalette: kSkinTicketVintageLightPalette,
);

/// `ticket_modern` 皮肤浅色色板常量（供需要编译期 `const` 的绘制组件直接引用）。
const TimeSkinPalette kSkinTicketModernLightPalette = TimeSkinPalette(
  bgStart: Color(0xFFEBF7FE),
  bgEnd: Color(0xFFCBE9F8),
  border: Color(0xFF9ACCE6),
  ink: Color(0xFF10283B),
  ink2: Color(0xFF2B4F6B),
  accent: Color(0xFF125C94),
  accentSoft: Color(0x24125C94),
  badgeBg: Color(0xFF125C94),
  badgeText: Color(0xFFFFFFFF),
  track: Color(0x30125C94),
  tape: Color(0xCC72B4DB),
);

const TimeSkinMeta _skinTicketModern = TimeSkinMeta(
  id: 'ticket_modern',
  label: '新式蓝票',
  shortLabel: '新式蓝票',
  desc: 'G520 高铁蓝',
  scope: 'exclusive',
  templates: ['ticket'],
  art: false,
  trainTicket: true,
  isDynamic: false,
  translucent: false,
  photo: false,
  minSdk: 21,
  previewStart: Color(0xFFEBF7FE),
  previewEnd: Color(0xFFCBE9F8),
  lightPalette: kSkinTicketModernLightPalette,
);

/// `ticket_boarding` 皮肤浅色色板常量（供需要编译期 `const` 的绘制组件直接引用）。
const TimeSkinPalette kSkinTicketBoardingLightPalette = TimeSkinPalette(
  bgStart: Color(0xFFFFFFFF),
  bgEnd: Color(0xFFF2F7FC),
  border: Color(0xFFC8D9EB),
  ink: Color(0xFF0D2238),
  ink2: Color(0xFF3D5A78),
  accent: Color(0xFF134B84),
  accentSoft: Color(0x1F134B84),
  badgeBg: Color(0xFF134B84),
  badgeText: Color(0xFFFFFFFF),
  track: Color(0x2E134B84),
  tape: Color(0xCCD4A44A),
);

const TimeSkinMeta _skinTicketBoarding = TimeSkinMeta(
  id: 'ticket_boarding',
  label: '登机牌',
  shortLabel: '登机牌',
  desc: 'CA520 航线码',
  scope: 'exclusive',
  templates: ['ticket'],
  art: false,
  trainTicket: true,
  isDynamic: false,
  translucent: false,
  photo: false,
  minSdk: 21,
  previewStart: Color(0xFF12457A),
  previewEnd: Color(0xFFF2F7FC),
  lightPalette: kSkinTicketBoardingLightPalette,
);

/// `journal_polaroid` 皮肤浅色色板常量（供需要编译期 `const` 的绘制组件直接引用）。
const TimeSkinPalette kSkinJournalPolaroidLightPalette = TimeSkinPalette(
  bgStart: Color(0xFFFFFFFF),
  bgEnd: Color(0xFFF4EFE8),
  border: Color(0xFFDED4C6),
  ink: Color(0xFF24201C),
  ink2: Color(0xFF645B52),
  accent: Color(0xFF9A5219),
  accentSoft: Color(0x249A5219),
  badgeBg: Color(0xFF9A5219),
  badgeText: Color(0xFFFFFFFF),
  track: Color(0x309A5219),
  tape: Color(0xCCF0D8B8),
);

const TimeSkinMeta _skinJournalPolaroid = TimeSkinMeta(
  id: 'journal_polaroid',
  label: '拍立得',
  shortLabel: '拍立得',
  desc: '白框手写留白',
  scope: 'exclusive',
  templates: ['journal'],
  art: true,
  trainTicket: false,
  isDynamic: false,
  translucent: false,
  photo: false,
  minSdk: 21,
  previewStart: Color(0xFFFFFFFF),
  previewEnd: Color(0xFFEDE5D8),
  lightPalette: kSkinJournalPolaroidLightPalette,
);

/// `journal_chalk` 皮肤浅色色板常量（供需要编译期 `const` 的绘制组件直接引用）。
const TimeSkinPalette kSkinJournalChalkLightPalette = TimeSkinPalette(
  bgStart: Color(0xFF1F3229),
  bgEnd: Color(0xFF16251E),
  border: Color(0xFF8B6441),
  ink: Color(0xFFF5F2E8),
  ink2: Color(0xFFC9CFC4),
  accent: Color(0xFFF4CA7B),
  accentSoft: Color(0x33F4CA7B),
  badgeBg: Color(0xFFF4CA7B),
  badgeText: Color(0xFF1B2821),
  track: Color(0x38FFFFFF),
  tape: Color(0xBB8B6441),
);

const TimeSkinMeta _skinJournalChalk = TimeSkinMeta(
  id: 'journal_chalk',
  label: '黑板粉笔',
  shortLabel: '黑板粉笔',
  desc: '墨绿木框手写风',
  scope: 'exclusive',
  templates: ['journal'],
  art: true,
  trainTicket: false,
  isDynamic: false,
  translucent: false,
  photo: false,
  minSdk: 21,
  previewStart: Color(0xFF1F3229),
  previewEnd: Color(0xFF16251E),
  lightPalette: kSkinJournalChalkLightPalette,
);

/// `milestone_sprout` 皮肤浅色色板常量（供需要编译期 `const` 的绘制组件直接引用）。
const TimeSkinPalette kSkinMilestoneSproutLightPalette = TimeSkinPalette(
  bgStart: Color(0xFFF4FAF2),
  bgEnd: Color(0xFFE2F0DF),
  border: Color(0xFFBDD4B8),
  ink: Color(0xFF1B3322),
  ink2: Color(0xFF3F5D47),
  accent: Color(0xFF2C6A42),
  accentSoft: Color(0x242C6A42),
  badgeBg: Color(0xFF2C6A42),
  badgeText: Color(0xFFFFFFFF),
  track: Color(0x2E2C6A42),
  tape: Color(0xCC8BC094),
);

const TimeSkinMeta _skinMilestoneSprout = TimeSkinMeta(
  id: 'milestone_sprout',
  label: '植物生长',
  shortLabel: '植物生长',
  desc: '随进度五阶段萌芽',
  scope: 'exclusive',
  templates: ['milestone'],
  art: true,
  trainTicket: false,
  isDynamic: false,
  translucent: false,
  photo: false,
  minSdk: 21,
  previewStart: Color(0xFFF4FAF2),
  previewEnd: Color(0xFFD5EBCF),
  lightPalette: kSkinMilestoneSproutLightPalette,
);

/// `milestone_summit` 皮肤浅色色板常量（供需要编译期 `const` 的绘制组件直接引用）。
const TimeSkinPalette kSkinMilestoneSummitLightPalette = TimeSkinPalette(
  bgStart: Color(0xFFECF3FA),
  bgEnd: Color(0xFFD4E4F2),
  border: Color(0xFFAFC8DE),
  ink: Color(0xFF14283C),
  ink2: Color(0xFF3C566E),
  accent: Color(0xFF9E361B),
  accentSoft: Color(0x249E361B),
  badgeBg: Color(0xFF9E361B),
  badgeText: Color(0xFFFFFFFF),
  track: Color(0x2E14283C),
  tape: Color(0xCC7FA4C4),
);

const TimeSkinMeta _skinMilestoneSummit = TimeSkinMeta(
  id: 'milestone_summit',
  label: '登山海拔',
  shortLabel: '登山海拔',
  desc: '群山轨迹与登顶旗',
  scope: 'exclusive',
  templates: ['milestone'],
  art: true,
  trainTicket: false,
  isDynamic: false,
  translucent: false,
  photo: false,
  minSdk: 21,
  previewStart: Color(0xFFECF3FA),
  previewEnd: Color(0xFFC4D9EC),
  lightPalette: kSkinMilestoneSummitLightPalette,
);

/// `milestone_stamps` 皮肤浅色色板常量（供需要编译期 `const` 的绘制组件直接引用）。
const TimeSkinPalette kSkinMilestoneStampsLightPalette = TimeSkinPalette(
  bgStart: Color(0xFFFAF5EB),
  bgEnd: Color(0xFFEFE5D3),
  border: Color(0xFFD9C9B0),
  ink: Color(0xFF2D241C),
  ink2: Color(0xFF635343),
  accent: Color(0xFFA2352C),
  accentSoft: Color(0x24A2352C),
  badgeBg: Color(0xFFA2352C),
  badgeText: Color(0xFFFFFFFF),
  track: Color(0x2E635343),
  tape: Color(0xCCD0B896),
);

const TimeSkinMeta _skinMilestoneStamps = TimeSkinMeta(
  id: 'milestone_stamps',
  label: '集章册',
  shortLabel: '集章册',
  desc: '格位打卡朱红印章',
  scope: 'exclusive',
  templates: ['milestone'],
  art: true,
  trainTicket: false,
  isDynamic: false,
  translucent: false,
  photo: false,
  minSdk: 21,
  previewStart: Color(0xFFFAF5EB),
  previewEnd: Color(0xFFEFE5D3),
  lightPalette: kSkinMilestoneStampsLightPalette,
);

/// `love_constellation` 皮肤浅色色板常量（供需要编译期 `const` 的绘制组件直接引用）。
const TimeSkinPalette kSkinLoveConstellationLightPalette = TimeSkinPalette(
  bgStart: Color(0xFF111A2E),
  bgEnd: Color(0xFF1D2B4A),
  border: Color(0xFF3B4F78),
  ink: Color(0xFFF4F6FC),
  ink2: Color(0xFFC2CEE6),
  accent: Color(0xFFF5C37B),
  accentSoft: Color(0x33F5C37B),
  badgeBg: Color(0xFFF5C37B),
  badgeText: Color(0xFF152038),
  track: Color(0x33FFFFFF),
  tape: Color(0xBB5B72A3),
);

const TimeSkinMeta _skinLoveConstellation = TimeSkinMeta(
  id: 'love_constellation',
  label: '双星星图',
  shortLabel: '星图',
  desc: '午夜星座与金轨环',
  scope: 'exclusive',
  templates: ['love'],
  art: true,
  trainTicket: false,
  isDynamic: false,
  translucent: false,
  photo: false,
  minSdk: 21,
  previewStart: Color(0xFF111A2E),
  previewEnd: Color(0xFF24365B),
  lightPalette: kSkinLoveConstellationLightPalette,
);

/// `love_film` 皮肤浅色色板常量（供需要编译期 `const` 的绘制组件直接引用）。
const TimeSkinPalette kSkinLoveFilmLightPalette = TimeSkinPalette(
  bgStart: Color(0xFF1E1A18),
  bgEnd: Color(0xFF141110),
  border: Color(0xFF4A3E36),
  ink: Color(0xFFF6EFE6),
  ink2: Color(0xFFC8B8A8),
  accent: Color(0xFFE8A254),
  accentSoft: Color(0x33E8A254),
  badgeBg: Color(0xFFE8A254),
  badgeText: Color(0xFF1A1512),
  track: Color(0x38FFFFFF),
  tape: Color(0xBB7D5F42),
);

const TimeSkinMeta _skinLoveFilm = TimeSkinMeta(
  id: 'love_film',
  label: '胶片三帧',
  shortLabel: '胶片三帧',
  desc: '电影齿孔与暖金格',
  scope: 'exclusive',
  templates: ['love'],
  art: true,
  trainTicket: false,
  isDynamic: false,
  translucent: false,
  photo: false,
  minSdk: 21,
  previewStart: Color(0xFF1E1A18),
  previewEnd: Color(0xFFE8A254),
  lightPalette: kSkinLoveFilmLightPalette,
);

/// `ticket_cinema` 皮肤浅色色板常量（供需要编译期 `const` 的绘制组件直接引用）。
const TimeSkinPalette kSkinTicketCinemaLightPalette = TimeSkinPalette(
  bgStart: Color(0xFFFDF4E7),
  bgEnd: Color(0xFFF2E0C4),
  border: Color(0xFFC49A62),
  ink: Color(0xFF2C1A16),
  ink2: Color(0xFF634038),
  accent: Color(0xFF9E2428),
  accentSoft: Color(0x249E2428),
  badgeBg: Color(0xFF9E2428),
  badgeText: Color(0xFFFFFFFF),
  track: Color(0x309E2428),
  tape: Color(0xCCC49A62),
);

const TimeSkinMeta _skinTicketCinema = TimeSkinMeta(
  id: 'ticket_cinema',
  label: '电影票',
  shortLabel: '电影票',
  desc: '影院红金内凹票根',
  scope: 'exclusive',
  templates: ['ticket'],
  art: true,
  trainTicket: false,
  isDynamic: false,
  translucent: false,
  photo: false,
  minSdk: 21,
  previewStart: Color(0xFFFDF4E7),
  previewEnd: Color(0xFF9E2428),
  lightPalette: kSkinTicketCinemaLightPalette,
);

/// `ticket_concert` 皮肤浅色色板常量（供需要编译期 `const` 的绘制组件直接引用）。
const TimeSkinPalette kSkinTicketConcertLightPalette = TimeSkinPalette(
  bgStart: Color(0xFF1D1530),
  bgEnd: Color(0xFF2F1E4D),
  border: Color(0xFF6D4DA8),
  ink: Color(0xFFF8F3FF),
  ink2: Color(0xFFD4C2F0),
  accent: Color(0xFFF7B764),
  accentSoft: Color(0x33F7B764),
  badgeBg: Color(0xFFF7B764),
  badgeText: Color(0xFF1C142E),
  track: Color(0x38FFFFFF),
  tape: Color(0xBB8B68CC),
);

const TimeSkinMeta _skinTicketConcert = TimeSkinMeta(
  id: 'ticket_concert',
  label: '演唱会门票',
  shortLabel: '演唱会',
  desc: '暗紫荧光与镭射带',
  scope: 'exclusive',
  templates: ['ticket'],
  art: true,
  trainTicket: false,
  isDynamic: false,
  translucent: false,
  photo: false,
  minSdk: 21,
  previewStart: Color(0xFF1D1530),
  previewEnd: Color(0xFF6D4DA8),
  lightPalette: kSkinTicketConcertLightPalette,
);

/// `ticket_metro` 皮肤浅色色板常量（供需要编译期 `const` 的绘制组件直接引用）。
const TimeSkinPalette kSkinTicketMetroLightPalette = TimeSkinPalette(
  bgStart: Color(0xFFEFF8F8),
  bgEnd: Color(0xFFD8ECEC),
  border: Color(0xFFA4CDCD),
  ink: Color(0xFF133033),
  ink2: Color(0xFF385E62),
  accent: Color(0xFF0E6B74),
  accentSoft: Color(0x240E6B74),
  badgeBg: Color(0xFF0E6B74),
  badgeText: Color(0xFFFFFFFF),
  track: Color(0x2E0E6B74),
  tape: Color(0xCC5EA5AD),
);

const TimeSkinMeta _skinTicketMetro = TimeSkinMeta(
  id: 'ticket_metro',
  label: '地铁卡',
  shortLabel: '地铁卡',
  desc: '城轨青白线路站点',
  scope: 'exclusive',
  templates: ['ticket'],
  art: true,
  trainTicket: false,
  isDynamic: false,
  translucent: false,
  photo: false,
  minSdk: 21,
  previewStart: Color(0xFFEFF8F8),
  previewEnd: Color(0xFF0E6B74),
  lightPalette: kSkinTicketMetroLightPalette,
);

/// `season_spring_festival` 皮肤浅色色板常量（供需要编译期 `const` 的绘制组件直接引用）。
const TimeSkinPalette kSkinSeasonSpringFestivalLightPalette = TimeSkinPalette(
  bgStart: Color(0xFF8F1F1D),
  bgEnd: Color(0xFF631110),
  border: Color(0xFFC99B4E),
  ink: Color(0xFFFFF7E6),
  ink2: Color(0xFFF2DFB8),
  accent: Color(0xFFF8D88A),
  accentSoft: Color(0x33F8D88A),
  badgeBg: Color(0xFFF8D88A),
  badgeText: Color(0xFF5E1210),
  track: Color(0x40F8D88A),
  tape: Color(0xCCC99B4E),
);

const TimeSkinMeta _skinSeasonSpringFestival = TimeSkinMeta(
  id: 'season_spring_festival',
  label: '春节红金',
  shortLabel: '春节',
  desc: '腊月末至元宵限定',
  scope: 'seasonal',
  templates: ['love', 'journal', 'milestone', 'ticket'],
  art: false,
  trainTicket: false,
  isDynamic: false,
  translucent: false,
  photo: false,
  minSdk: 21,
  previewStart: Color(0xFF8F1F1D),
  previewEnd: Color(0xFFF8D88A),
  lightPalette: kSkinSeasonSpringFestivalLightPalette,
);

/// `season_mid_autumn` 皮肤浅色色板常量（供需要编译期 `const` 的绘制组件直接引用）。
const TimeSkinPalette kSkinSeasonMidAutumnLightPalette = TimeSkinPalette(
  bgStart: Color(0xFF17233D),
  bgEnd: Color(0xFF243558),
  border: Color(0xFF48608F),
  ink: Color(0xFFF6F1DF),
  ink2: Color(0xFFCFD6E6),
  accent: Color(0xFFF5CB78),
  accentSoft: Color(0x33F5CB78),
  badgeBg: Color(0xFFF5CB78),
  badgeText: Color(0xFF18243D),
  track: Color(0x38FFFFFF),
  tape: Color(0xBBF5CB78),
);

const TimeSkinMeta _skinSeasonMidAutumn = TimeSkinMeta(
  id: 'season_mid_autumn',
  label: '中秋月夜',
  shortLabel: '中秋',
  desc: '八月十三至十七限定',
  scope: 'seasonal',
  templates: ['love', 'journal', 'milestone', 'ticket'],
  art: false,
  trainTicket: false,
  isDynamic: false,
  translucent: false,
  photo: false,
  minSdk: 21,
  previewStart: Color(0xFF17233D),
  previewEnd: Color(0xFFF5CB78),
  lightPalette: kSkinSeasonMidAutumnLightPalette,
);

/// `season_christmas` 皮肤浅色色板常量（供需要编译期 `const` 的绘制组件直接引用）。
const TimeSkinPalette kSkinSeasonChristmasLightPalette = TimeSkinPalette(
  bgStart: Color(0xFF1A3528),
  bgEnd: Color(0xFF12261C),
  border: Color(0xFF4B705C),
  ink: Color(0xFFF6F8F5),
  ink2: Color(0xFFCCD6CE),
  accent: Color(0xFFF0C674),
  accentSoft: Color(0x33F0C674),
  badgeBg: Color(0xFFB83B35),
  badgeText: Color(0xFFFFFFFF),
  track: Color(0x38FFFFFF),
  tape: Color(0xCCB83B35),
);

const TimeSkinMeta _skinSeasonChristmas = TimeSkinMeta(
  id: 'season_christmas',
  label: '圣诞松红',
  shortLabel: '圣诞',
  desc: '平安夜与圣诞周限定',
  scope: 'seasonal',
  templates: ['love', 'journal', 'milestone', 'ticket'],
  art: false,
  trainTicket: false,
  isDynamic: false,
  translucent: false,
  photo: false,
  minSdk: 21,
  previewStart: Color(0xFF1A3528),
  previewEnd: Color(0xFFC84B45),
  lightPalette: kSkinSeasonChristmasLightPalette,
);

/// `season_sakura` 皮肤浅色色板常量（供需要编译期 `const` 的绘制组件直接引用）。
const TimeSkinPalette kSkinSeasonSakuraLightPalette = TimeSkinPalette(
  bgStart: Color(0xFFFFF5F8),
  bgEnd: Color(0xFFFADEE8),
  border: Color(0xFFE8B6C8),
  ink: Color(0xFF421E2B),
  ink2: Color(0xFF6F3A4D),
  accent: Color(0xFF9E2F57),
  accentSoft: Color(0x249E2F57),
  badgeBg: Color(0xFF9E2F57),
  badgeText: Color(0xFFFFFFFF),
  track: Color(0x2E9E2F57),
  tape: Color(0xCCF09CB8),
);

const TimeSkinMeta _skinSeasonSakura = TimeSkinMeta(
  id: 'season_sakura',
  label: '樱花季',
  shortLabel: '樱花季',
  desc: '三月下旬至四月中限定',
  scope: 'seasonal',
  templates: ['love', 'journal', 'milestone', 'ticket'],
  art: false,
  trainTicket: false,
  isDynamic: false,
  translucent: false,
  photo: false,
  minSdk: 21,
  previewStart: Color(0xFFFFF5F8),
  previewEnd: Color(0xFFF4B8CD),
  lightPalette: kSkinSeasonSakuraLightPalette,
);

/// 获取皮肤展示名（支持紧凑模式 [short]）。
String timeSkinLabel(String skinId, {bool short = false}) {
  if (skinId.isEmpty) return short ? '跟随事件默认' : '跟随默认';
  final meta = kTimeSkinById[skinId];
  if (meta == null) return skinId;
  return short ? meta.shortLabel : meta.label;
}

/// 获取皮肤完整色板；深色优先取 `darkPalette`，缺省时回退 `lightPalette`。
TimeSkinPalette? timeSkinPalette(String skinId, {bool isDark = false}) {
  final meta = kTimeSkinById[skinId];
  if (meta == null) return null;
  if (isDark && meta.darkPalette != null) return meta.darkPalette;
  return meta.lightPalette;
}

/// 判断皮肤是否为全幅 Canvas 专属艺术直绘皮肤。
bool isSpecialArtTimeSkin(String skinId) =>
    kTimeSkinById[skinId]?.art ?? false;

/// 获取指定模板下按「专属优先 + 通用兜底」排列的合法皮肤 ID 列表。
List<String> generatedAllowedSkinsForTemplate(String template) => switch (template) {
      'love' => const [...kLoveExclusiveSkins, ...kSeasonalTimeWidgetSkins, ...kGeneralTimeWidgetSkins],
      'journal' => const [...kJournalExclusiveSkins, ...kSeasonalTimeWidgetSkins, ...kGeneralTimeWidgetSkins],
      'milestone' => const [...kMilestoneExclusiveSkins, ...kSeasonalTimeWidgetSkins, ...kGeneralTimeWidgetSkins],
      'ticket' => const [...kTicketExclusiveSkins, ...kSeasonalTimeWidgetSkins, ...kGeneralTimeWidgetSkins],
      _ => const [...kSeasonalTimeWidgetSkins, ...kGeneralTimeWidgetSkins],
    };
