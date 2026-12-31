// GENERATED CODE - DO NOT MODIFY BY HAND
// 来源：assets/skins/skins.json
// 重新生成命令：dart run tool/gen_skins.dart
package com.poopedyet.app.widget

import android.graphics.Color
import com.poopedyet.app.R

/**
 * 时光小组件皮肤单一真理源（由 `tool/gen_skins.dart` 自动生成）。
 */
internal object TimeSkins {

    val generalSkins: List<String> = listOf("follow_app", "paper", "rose", "matcha", "starry", "glass", "material_you", "photo")
    val seasonalSkins: List<String> = listOf("season_spring_festival", "season_mid_autumn", "season_christmas", "season_sakura")
    val dynamicSkins: List<String> = listOf("material_you")
    val loveExclusiveSkins: List<String> = listOf("love_letter", "love_vinyl", "love_constellation", "love_film")
    val journalExclusiveSkins: List<String> = listOf("journal_calendar", "journal_polaroid", "journal_chalk")
    val milestoneExclusiveSkins: List<String> = listOf("milestone_odometer", "milestone_sprout", "milestone_summit", "milestone_stamps")
    val ticketExclusiveSkins: List<String> = listOf("ticket_vintage", "ticket_modern", "ticket_boarding", "ticket_cinema", "ticket_concert", "ticket_metro")
    val specialArtSkinIds: Set<String> = setOf("love_letter", "love_vinyl", "journal_calendar", "milestone_odometer", "journal_polaroid", "journal_chalk", "milestone_sprout", "milestone_summit", "milestone_stamps", "love_constellation", "love_film", "ticket_cinema", "ticket_concert", "ticket_metro")
    val trainTicketSkinIds: Set<String> = setOf("ticket_vintage", "ticket_modern", "ticket_boarding")

    fun allowedSkinsForTemplate(template: String): List<String> = when (template) {
        "love" -> loveExclusiveSkins + seasonalSkins + generalSkins
        "journal" -> journalExclusiveSkins + seasonalSkins + generalSkins
        "milestone" -> milestoneExclusiveSkins + seasonalSkins + generalSkins
        "ticket" -> ticketExclusiveSkins + seasonalSkins + generalSkins
        else -> seasonalSkins + generalSkins
    }

    fun isSpecialArtSkin(skinId: String): Boolean = skinId in specialArtSkinIds

    fun isTrainTicketSkin(skinId: String): Boolean = skinId in trainTicketSkinIds

    fun previewColors(skinId: String): Pair<Int, Int> = when (skinId) {
        "follow_app" -> Color.parseColor("#FAF5EC") to Color.parseColor("#A85F29")
        "paper" -> Color.parseColor("#FFFDF8") to Color.parseColor("#F3E8D8")
        "rose" -> Color.parseColor("#FFF4F2") to Color.parseColor("#F8C9C9")
        "matcha" -> Color.parseColor("#F4FAF4") to Color.parseColor("#D4E7DA")
        "starry" -> Color.parseColor("#162033") to Color.parseColor("#2B3B5E")
        "glass" -> Color.parseColor("#D9E8F5") to Color.parseColor("#FFFFFF")
        "material_you" -> Color.parseColor("#E4ECFA") to Color.parseColor("#4A6FA5")
        "photo" -> Color.parseColor("#8E5163") to Color.parseColor("#2D3250")
        "love_letter" -> Color.parseColor("#FDF8EF") to Color.parseColor("#B8463E")
        "love_vinyl" -> Color.parseColor("#4A2226") to Color.parseColor("#E8BA9E")
        "journal_calendar" -> Color.parseColor("#B83B32") to Color.parseColor("#FFFDF7")
        "milestone_odometer" -> Color.parseColor("#24201C") to Color.parseColor("#E59A4B")
        "ticket_vintage" -> Color.parseColor("#FDEFF0") to Color.parseColor("#F5D5D6")
        "ticket_modern" -> Color.parseColor("#EBF7FE") to Color.parseColor("#CBE9F8")
        "ticket_boarding" -> Color.parseColor("#12457A") to Color.parseColor("#F2F7FC")
        "journal_polaroid" -> Color.parseColor("#FFFFFF") to Color.parseColor("#EDE5D8")
        "journal_chalk" -> Color.parseColor("#1F3229") to Color.parseColor("#16251E")
        "milestone_sprout" -> Color.parseColor("#F4FAF2") to Color.parseColor("#D5EBCF")
        "milestone_summit" -> Color.parseColor("#ECF3FA") to Color.parseColor("#C4D9EC")
        "milestone_stamps" -> Color.parseColor("#FAF5EB") to Color.parseColor("#EFE5D3")
        "love_constellation" -> Color.parseColor("#111A2E") to Color.parseColor("#24365B")
        "love_film" -> Color.parseColor("#1E1A18") to Color.parseColor("#E8A254")
        "ticket_cinema" -> Color.parseColor("#FDF4E7") to Color.parseColor("#9E2428")
        "ticket_concert" -> Color.parseColor("#1D1530") to Color.parseColor("#6D4DA8")
        "ticket_metro" -> Color.parseColor("#EFF8F8") to Color.parseColor("#0E6B74")
        "season_spring_festival" -> Color.parseColor("#8F1F1D") to Color.parseColor("#F8D88A")
        "season_mid_autumn" -> Color.parseColor("#17233D") to Color.parseColor("#F5CB78")
        "season_christmas" -> Color.parseColor("#1A3528") to Color.parseColor("#C84B45")
        "season_sakura" -> Color.parseColor("#FFF5F8") to Color.parseColor("#F4B8CD")
        else -> Color.parseColor("#FFFDF8") to Color.parseColor("#F3E8D8")
    }

    fun displayName(skinId: String): String = when (skinId) {
        "" -> "跟随默认"
        "follow_app" -> "跟随主题"
        "paper" -> "经典暖纸"
        "rose" -> "玫瑰晚霞"
        "matcha" -> "抹茶微风"
        "starry" -> "星夜深蓝"
        "glass" -> "通透磨砂"
        "material_you" -> "动态取色"
        "photo" -> "原图背景"
        "love_letter" -> "情书邮戳"
        "love_vinyl" -> "黑胶情歌"
        "journal_calendar" -> "撕页日历"
        "milestone_odometer" -> "机械里程"
        "ticket_vintage" -> "老式红票"
        "ticket_modern" -> "新式蓝票"
        "ticket_boarding" -> "登机牌"
        "journal_polaroid" -> "拍立得"
        "journal_chalk" -> "黑板粉笔"
        "milestone_sprout" -> "植物生长"
        "milestone_summit" -> "登山海拔"
        "milestone_stamps" -> "集章册"
        "love_constellation" -> "双星星图"
        "love_film" -> "胶片三帧"
        "ticket_cinema" -> "电影票"
        "ticket_concert" -> "演唱会门票"
        "ticket_metro" -> "地铁卡"
        "season_spring_festival" -> "春节红金"
        "season_mid_autumn" -> "中秋月夜"
        "season_christmas" -> "圣诞松红"
        "season_sakura" -> "樱花季"
        else -> skinId
    }

    fun paletteOrNull(skinId: String, dark: Boolean = false): TimeWidgetRenderer.SkinPalette? = when (skinId) {
        "paper" -> TimeWidgetRenderer.SkinPalette(
            bgResId = R.drawable.bg_time_skin_paper,
            bgStart = Color.parseColor(if (dark) "#241F1A" else "#FFFDF8"),
            bgEnd = Color.parseColor(if (dark) "#1A1613" else "#F3E8D8"),
            border = Color.parseColor(if (dark) "#3E342C" else "#E6D8C3"),
            ink = Color.parseColor(if (dark) "#F2EAE0" else "#2E2622"),
            ink2 = Color.parseColor(if (dark) "#C4B6A6" else "#635447"),
            accent = Color.parseColor(if (dark) "#EEAA6E" else "#9A5219"),
            accentSoft = Color.parseColor(if (dark) "#38291D" else "#F7E5D2"),
            badgeBg = Color.parseColor(if (dark) "#A85F29" else "#9A5219"),
            badgeText = Color.parseColor(if (dark) "#FFFFFF" else "#FFFFFF"),
            track = Color.parseColor(if (dark) "#4052453A" else "#EADCC8"),
            tape = Color.parseColor(if (dark) "#99C49E76" else "#D9E7C8A0"),
        )
        "rose" -> TimeWidgetRenderer.SkinPalette(
            bgResId = R.drawable.bg_time_skin_rose,
            bgStart = Color.parseColor(if (dark) "#341C21" else "#FFF4F2"),
            bgEnd = Color.parseColor(if (dark) "#231216" else "#F8C9C9"),
            border = Color.parseColor(if (dark) "#58323B" else "#F1B8B8"),
            ink = Color.parseColor(if (dark) "#FCEFF1" else "#451C24"),
            ink2 = Color.parseColor(if (dark) "#DFB8C1" else "#733A46"),
            accent = Color.parseColor(if (dark) "#F49BAD" else "#942537"),
            accentSoft = Color.parseColor(if (dark) "#38F49BAD" else "#26942537"),
            badgeBg = Color.parseColor(if (dark) "#9E3548" else "#942537"),
            badgeText = Color.parseColor(if (dark) "#FFFFFF" else "#FFFFFF"),
            track = Color.parseColor(if (dark) "#30FFFFFF" else "#2E942537"),
            tape = Color.parseColor(if (dark) "#99D8889A" else "#CCF29DA9"),
        )
        "matcha" -> TimeWidgetRenderer.SkinPalette(
            bgResId = R.drawable.bg_time_skin_matcha,
            bgStart = Color.parseColor(if (dark) "#1B2920" else "#F4FAF4"),
            bgEnd = Color.parseColor(if (dark) "#131D16" else "#D4E7DA"),
            border = Color.parseColor(if (dark) "#304938" else "#C0DBC8"),
            ink = Color.parseColor(if (dark) "#ECF5EE" else "#1E3527"),
            ink2 = Color.parseColor(if (dark) "#B7CFBC" else "#3E5E49"),
            accent = Color.parseColor(if (dark) "#87CA9C" else "#2E6645"),
            accentSoft = Color.parseColor(if (dark) "#3387CA9C" else "#242E6645"),
            badgeBg = Color.parseColor(if (dark) "#356E4B" else "#2E6645"),
            badgeText = Color.parseColor(if (dark) "#FFFFFF" else "#FFFFFF"),
            track = Color.parseColor(if (dark) "#30FFFFFF" else "#2E2E6645"),
            tape = Color.parseColor(if (dark) "#9976A885" else "#CC9BC4A8"),
        )
        "starry" -> TimeWidgetRenderer.SkinPalette(
            bgResId = R.drawable.bg_time_skin_starry,
            bgStart = Color.parseColor("#162033"),
            bgEnd = Color.parseColor("#2B3B5E"),
            border = Color.parseColor("#384D75"),
            ink = Color.parseColor("#F5F7FC"),
            ink2 = Color.parseColor("#C4D1EA"),
            accent = Color.parseColor("#F4BE78"),
            accentSoft = Color.parseColor("#33F4BE78"),
            badgeBg = Color.parseColor("#F4BE78"),
            badgeText = Color.parseColor("#1A2438"),
            track = Color.parseColor("#2EFFFFFF"),
            tape = Color.parseColor("#BB5A73A6"),
        )
        "glass" -> TimeWidgetRenderer.SkinPalette(
            bgResId = R.drawable.bg_time_skin_glass,
            bgStart = Color.parseColor(if (dark) "#E61B232E" else "#EAF0F7FC"),
            bgEnd = Color.parseColor(if (dark) "#DB131A23" else "#DDE0EBF5"),
            border = Color.parseColor(if (dark) "#40FFFFFF" else "#F2FFFFFF"),
            ink = Color.parseColor(if (dark) "#F2F6FA" else "#1E242D"),
            ink2 = Color.parseColor(if (dark) "#C0CCD8" else "#414B5B"),
            accent = Color.parseColor(if (dark) "#8CC4EC" else "#265572"),
            accentSoft = Color.parseColor(if (dark) "#308CC4EC" else "#24265572"),
            badgeBg = Color.parseColor(if (dark) "#366D92" else "#265572"),
            badgeText = Color.parseColor(if (dark) "#FFFFFF" else "#FFFFFF"),
            track = Color.parseColor(if (dark) "#33FFFFFF" else "#2E265572"),
            tape = Color.parseColor(if (dark) "#996C8CA8" else "#BB82A4BE"),
        )
        "photo" -> TimeWidgetRenderer.SkinPalette(
            bgResId = R.drawable.bg_time_skin_photo,
            bgStart = Color.parseColor("#8E5163"),
            bgEnd = Color.parseColor("#2D3250"),
            border = Color.parseColor("#40FFFFFF"),
            ink = Color.parseColor("#FFFFFF"),
            ink2 = Color.parseColor("#F0FFF8F0"),
            accent = Color.parseColor("#FFD093"),
            accentSoft = Color.parseColor("#44FFFFFF"),
            badgeBg = Color.parseColor("#66FFFFFF"),
            badgeText = Color.parseColor("#FFFFFF"),
            track = Color.parseColor("#44FFFFFF"),
            tape = Color.parseColor("#99FFEBD0"),
        )
        "love_letter" -> TimeWidgetRenderer.SkinPalette(
            bgResId = R.drawable.bg_time_skin_paper,
            bgStart = Color.parseColor("#FDF8EF"),
            bgEnd = Color.parseColor("#F5E8D4"),
            border = Color.parseColor("#C4564E"),
            ink = Color.parseColor("#34221D"),
            ink2 = Color.parseColor("#7E6256"),
            accent = Color.parseColor("#A83832"),
            accentSoft = Color.parseColor("#24A83832"),
            badgeBg = Color.parseColor("#A83832"),
            badgeText = Color.parseColor("#FFFFFF"),
            track = Color.parseColor("#E0C6BE"),
            tape = Color.parseColor("#CCC4564E"),
        )
        "love_vinyl" -> TimeWidgetRenderer.SkinPalette(
            bgResId = R.drawable.bg_time_skin_dark,
            bgStart = Color.parseColor("#4A2226"),
            bgEnd = Color.parseColor("#241418"),
            border = Color.parseColor("#6A3A3E"),
            ink = Color.parseColor("#FFF6F2"),
            ink2 = Color.parseColor("#D6B8B4"),
            accent = Color.parseColor("#E8B2A4"),
            accentSoft = Color.parseColor("#33E8B2A4"),
            badgeBg = Color.parseColor("#A63634"),
            badgeText = Color.parseColor("#FFFFFF"),
            track = Color.parseColor("#40FFFFFF"),
            tape = Color.parseColor("#99E8B2A4"),
        )
        "journal_calendar" -> TimeWidgetRenderer.SkinPalette(
            bgResId = R.drawable.bg_time_skin_paper,
            bgStart = Color.parseColor("#FFFDF8"),
            bgEnd = Color.parseColor("#F6EFE2"),
            border = Color.parseColor("#DACEBE"),
            ink = Color.parseColor("#2A201D"),
            ink2 = Color.parseColor("#72645A"),
            accent = Color.parseColor("#B83B32"),
            accentSoft = Color.parseColor("#24B83B32"),
            badgeBg = Color.parseColor("#B83B32"),
            badgeText = Color.parseColor("#FFFFFF"),
            track = Color.parseColor("#30B83B32"),
            tape = Color.parseColor("#CCB83B32"),
        )
        "milestone_odometer" -> TimeWidgetRenderer.SkinPalette(
            bgResId = R.drawable.bg_time_skin_dark,
            bgStart = Color.parseColor("#2C2621"),
            bgEnd = Color.parseColor("#181513"),
            border = Color.parseColor("#5C5248"),
            ink = Color.parseColor("#F5EFE6"),
            ink2 = Color.parseColor("#9E9286"),
            accent = Color.parseColor("#E59A4B"),
            accentSoft = Color.parseColor("#33E59A4B"),
            badgeBg = Color.parseColor("#E59A4B"),
            badgeText = Color.parseColor("#1C1814"),
            track = Color.parseColor("#4460564C"),
            tape = Color.parseColor("#99E59A4B"),
        )
        "ticket_vintage" -> TimeWidgetRenderer.SkinPalette(
            bgResId = R.drawable.bg_time_skin_vintage,
            bgStart = Color.parseColor("#FDEFF0"),
            bgEnd = Color.parseColor("#F5D5D6"),
            border = Color.parseColor("#E2B5B6"),
            ink = Color.parseColor("#3B1815"),
            ink2 = Color.parseColor("#6E332C"),
            accent = Color.parseColor("#A82820"),
            accentSoft = Color.parseColor("#26A82820"),
            badgeBg = Color.parseColor("#A82820"),
            badgeText = Color.parseColor("#FFFFFF"),
            track = Color.parseColor("#30A82820"),
            tape = Color.parseColor("#CCD98A82"),
        )
        "ticket_modern" -> TimeWidgetRenderer.SkinPalette(
            bgResId = R.drawable.bg_time_skin_modern,
            bgStart = Color.parseColor("#EBF7FE"),
            bgEnd = Color.parseColor("#CBE9F8"),
            border = Color.parseColor("#9ACCE6"),
            ink = Color.parseColor("#10283B"),
            ink2 = Color.parseColor("#2B4F6B"),
            accent = Color.parseColor("#125C94"),
            accentSoft = Color.parseColor("#24125C94"),
            badgeBg = Color.parseColor("#125C94"),
            badgeText = Color.parseColor("#FFFFFF"),
            track = Color.parseColor("#30125C94"),
            tape = Color.parseColor("#CC72B4DB"),
        )
        "ticket_boarding" -> TimeWidgetRenderer.SkinPalette(
            bgResId = R.drawable.bg_time_skin_boarding,
            bgStart = Color.parseColor("#FFFFFF"),
            bgEnd = Color.parseColor("#F2F7FC"),
            border = Color.parseColor("#C8D9EB"),
            ink = Color.parseColor("#0D2238"),
            ink2 = Color.parseColor("#3D5A78"),
            accent = Color.parseColor("#134B84"),
            accentSoft = Color.parseColor("#1F134B84"),
            badgeBg = Color.parseColor("#134B84"),
            badgeText = Color.parseColor("#FFFFFF"),
            track = Color.parseColor("#2E134B84"),
            tape = Color.parseColor("#CCD4A44A"),
        )
        "journal_polaroid" -> TimeWidgetRenderer.SkinPalette(
            bgResId = R.drawable.bg_time_skin_paper,
            bgStart = Color.parseColor("#FFFFFF"),
            bgEnd = Color.parseColor("#F4EFE8"),
            border = Color.parseColor("#DED4C6"),
            ink = Color.parseColor("#24201C"),
            ink2 = Color.parseColor("#645B52"),
            accent = Color.parseColor("#9A5219"),
            accentSoft = Color.parseColor("#249A5219"),
            badgeBg = Color.parseColor("#9A5219"),
            badgeText = Color.parseColor("#FFFFFF"),
            track = Color.parseColor("#309A5219"),
            tape = Color.parseColor("#CCF0D8B8"),
        )
        "journal_chalk" -> TimeWidgetRenderer.SkinPalette(
            bgResId = R.drawable.bg_time_skin_dark,
            bgStart = Color.parseColor("#1F3229"),
            bgEnd = Color.parseColor("#16251E"),
            border = Color.parseColor("#8B6441"),
            ink = Color.parseColor("#F5F2E8"),
            ink2 = Color.parseColor("#C9CFC4"),
            accent = Color.parseColor("#F4CA7B"),
            accentSoft = Color.parseColor("#33F4CA7B"),
            badgeBg = Color.parseColor("#F4CA7B"),
            badgeText = Color.parseColor("#1B2821"),
            track = Color.parseColor("#38FFFFFF"),
            tape = Color.parseColor("#BB8B6441"),
        )
        "milestone_sprout" -> TimeWidgetRenderer.SkinPalette(
            bgResId = R.drawable.bg_time_skin_matcha,
            bgStart = Color.parseColor("#F4FAF2"),
            bgEnd = Color.parseColor("#E2F0DF"),
            border = Color.parseColor("#BDD4B8"),
            ink = Color.parseColor("#1B3322"),
            ink2 = Color.parseColor("#3F5D47"),
            accent = Color.parseColor("#2C6A42"),
            accentSoft = Color.parseColor("#242C6A42"),
            badgeBg = Color.parseColor("#2C6A42"),
            badgeText = Color.parseColor("#FFFFFF"),
            track = Color.parseColor("#2E2C6A42"),
            tape = Color.parseColor("#CC8BC094"),
        )
        "milestone_summit" -> TimeWidgetRenderer.SkinPalette(
            bgResId = R.drawable.bg_time_skin_paper,
            bgStart = Color.parseColor("#ECF3FA"),
            bgEnd = Color.parseColor("#D4E4F2"),
            border = Color.parseColor("#AFC8DE"),
            ink = Color.parseColor("#14283C"),
            ink2 = Color.parseColor("#3C566E"),
            accent = Color.parseColor("#9E361B"),
            accentSoft = Color.parseColor("#249E361B"),
            badgeBg = Color.parseColor("#9E361B"),
            badgeText = Color.parseColor("#FFFFFF"),
            track = Color.parseColor("#2E14283C"),
            tape = Color.parseColor("#CC7FA4C4"),
        )
        "milestone_stamps" -> TimeWidgetRenderer.SkinPalette(
            bgResId = R.drawable.bg_time_skin_paper,
            bgStart = Color.parseColor("#FAF5EB"),
            bgEnd = Color.parseColor("#EFE5D3"),
            border = Color.parseColor("#D9C9B0"),
            ink = Color.parseColor("#2D241C"),
            ink2 = Color.parseColor("#635343"),
            accent = Color.parseColor("#A2352C"),
            accentSoft = Color.parseColor("#24A2352C"),
            badgeBg = Color.parseColor("#A2352C"),
            badgeText = Color.parseColor("#FFFFFF"),
            track = Color.parseColor("#2E635343"),
            tape = Color.parseColor("#CCD0B896"),
        )
        "love_constellation" -> TimeWidgetRenderer.SkinPalette(
            bgResId = R.drawable.bg_time_skin_starry,
            bgStart = Color.parseColor("#111A2E"),
            bgEnd = Color.parseColor("#1D2B4A"),
            border = Color.parseColor("#3B4F78"),
            ink = Color.parseColor("#F4F6FC"),
            ink2 = Color.parseColor("#C2CEE6"),
            accent = Color.parseColor("#F5C37B"),
            accentSoft = Color.parseColor("#33F5C37B"),
            badgeBg = Color.parseColor("#F5C37B"),
            badgeText = Color.parseColor("#152038"),
            track = Color.parseColor("#33FFFFFF"),
            tape = Color.parseColor("#BB5B72A3"),
        )
        "love_film" -> TimeWidgetRenderer.SkinPalette(
            bgResId = R.drawable.bg_time_skin_dark,
            bgStart = Color.parseColor("#1E1A18"),
            bgEnd = Color.parseColor("#141110"),
            border = Color.parseColor("#4A3E36"),
            ink = Color.parseColor("#F6EFE6"),
            ink2 = Color.parseColor("#C8B8A8"),
            accent = Color.parseColor("#E8A254"),
            accentSoft = Color.parseColor("#33E8A254"),
            badgeBg = Color.parseColor("#E8A254"),
            badgeText = Color.parseColor("#1A1512"),
            track = Color.parseColor("#38FFFFFF"),
            tape = Color.parseColor("#BB7D5F42"),
        )
        "ticket_cinema" -> TimeWidgetRenderer.SkinPalette(
            bgResId = R.drawable.bg_time_skin_paper,
            bgStart = Color.parseColor("#FDF4E7"),
            bgEnd = Color.parseColor("#F2E0C4"),
            border = Color.parseColor("#C49A62"),
            ink = Color.parseColor("#2C1A16"),
            ink2 = Color.parseColor("#634038"),
            accent = Color.parseColor("#9E2428"),
            accentSoft = Color.parseColor("#249E2428"),
            badgeBg = Color.parseColor("#9E2428"),
            badgeText = Color.parseColor("#FFFFFF"),
            track = Color.parseColor("#309E2428"),
            tape = Color.parseColor("#CCC49A62"),
        )
        "ticket_concert" -> TimeWidgetRenderer.SkinPalette(
            bgResId = R.drawable.bg_time_skin_dark,
            bgStart = Color.parseColor("#1D1530"),
            bgEnd = Color.parseColor("#2F1E4D"),
            border = Color.parseColor("#6D4DA8"),
            ink = Color.parseColor("#F8F3FF"),
            ink2 = Color.parseColor("#D4C2F0"),
            accent = Color.parseColor("#F7B764"),
            accentSoft = Color.parseColor("#33F7B764"),
            badgeBg = Color.parseColor("#F7B764"),
            badgeText = Color.parseColor("#1C142E"),
            track = Color.parseColor("#38FFFFFF"),
            tape = Color.parseColor("#BB8B68CC"),
        )
        "ticket_metro" -> TimeWidgetRenderer.SkinPalette(
            bgResId = R.drawable.bg_time_skin_modern,
            bgStart = Color.parseColor("#EFF8F8"),
            bgEnd = Color.parseColor("#D8ECEC"),
            border = Color.parseColor("#A4CDCD"),
            ink = Color.parseColor("#133033"),
            ink2 = Color.parseColor("#385E62"),
            accent = Color.parseColor("#0E6B74"),
            accentSoft = Color.parseColor("#240E6B74"),
            badgeBg = Color.parseColor("#0E6B74"),
            badgeText = Color.parseColor("#FFFFFF"),
            track = Color.parseColor("#2E0E6B74"),
            tape = Color.parseColor("#CC5EA5AD"),
        )
        "season_spring_festival" -> TimeWidgetRenderer.SkinPalette(
            bgResId = R.drawable.bg_time_skin_dark,
            bgStart = Color.parseColor("#8F1F1D"),
            bgEnd = Color.parseColor("#631110"),
            border = Color.parseColor("#C99B4E"),
            ink = Color.parseColor("#FFF7E6"),
            ink2 = Color.parseColor("#F2DFB8"),
            accent = Color.parseColor("#F8D88A"),
            accentSoft = Color.parseColor("#33F8D88A"),
            badgeBg = Color.parseColor("#F8D88A"),
            badgeText = Color.parseColor("#5E1210"),
            track = Color.parseColor("#40F8D88A"),
            tape = Color.parseColor("#CCC99B4E"),
        )
        "season_mid_autumn" -> TimeWidgetRenderer.SkinPalette(
            bgResId = R.drawable.bg_time_skin_starry,
            bgStart = Color.parseColor("#17233D"),
            bgEnd = Color.parseColor("#243558"),
            border = Color.parseColor("#48608F"),
            ink = Color.parseColor("#F6F1DF"),
            ink2 = Color.parseColor("#CFD6E6"),
            accent = Color.parseColor("#F5CB78"),
            accentSoft = Color.parseColor("#33F5CB78"),
            badgeBg = Color.parseColor("#F5CB78"),
            badgeText = Color.parseColor("#18243D"),
            track = Color.parseColor("#38FFFFFF"),
            tape = Color.parseColor("#BBF5CB78"),
        )
        "season_christmas" -> TimeWidgetRenderer.SkinPalette(
            bgResId = R.drawable.bg_time_skin_dark,
            bgStart = Color.parseColor("#1A3528"),
            bgEnd = Color.parseColor("#12261C"),
            border = Color.parseColor("#4B705C"),
            ink = Color.parseColor("#F6F8F5"),
            ink2 = Color.parseColor("#CCD6CE"),
            accent = Color.parseColor("#F0C674"),
            accentSoft = Color.parseColor("#33F0C674"),
            badgeBg = Color.parseColor("#B83B35"),
            badgeText = Color.parseColor("#FFFFFF"),
            track = Color.parseColor("#38FFFFFF"),
            tape = Color.parseColor("#CCB83B35"),
        )
        "season_sakura" -> TimeWidgetRenderer.SkinPalette(
            bgResId = R.drawable.bg_time_skin_rose,
            bgStart = Color.parseColor("#FFF5F8"),
            bgEnd = Color.parseColor("#FADEE8"),
            border = Color.parseColor("#E8B6C8"),
            ink = Color.parseColor("#421E2B"),
            ink2 = Color.parseColor("#6F3A4D"),
            accent = Color.parseColor("#9E2F57"),
            accentSoft = Color.parseColor("#249E2F57"),
            badgeBg = Color.parseColor("#9E2F57"),
            badgeText = Color.parseColor("#FFFFFF"),
            track = Color.parseColor("#2E9E2F57"),
            tape = Color.parseColor("#CCF09CB8"),
        )
        else -> null
    }
}
