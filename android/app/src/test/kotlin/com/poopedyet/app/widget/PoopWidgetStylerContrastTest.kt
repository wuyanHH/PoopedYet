package com.poopedyet.app.widget

import org.json.JSONObject
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test

/**
 * [PoopWidgetStyler] 深浅模式对比度与防不可读纯 JVM 单元测试。
 *
 * 覆盖范围：
 * 1. `classic` 浅色/深色全量文字与主按钮对比度；
 * 2. `follow_app` 在 `warm` / `cool` / `slate` / `oled` 四种纸张材质下的浅色与深色对比度；
 * 3. [PoopWidgetStyler.pickHighContrastOnColor] 与 [PoopWidgetStyler.ensureMinContrast] 边界保护；
 * 4. 快捷胶囊/小组件进行中态按钮（`liveFill` vs `onLiveFill`）与计时文本（`live` vs `cardLiveBg`）对比度。
 */
class PoopWidgetStylerContrastTest {

    private fun assertPaletteAccessible(label: String, p: PoopWidgetPalette) {
        val inkCr = PoopWidgetStyler.contrastRatio(p.ink, p.cardBg)
        val ink2Cr = PoopWidgetStyler.contrastRatio(p.ink2, p.cardBg)
        val ink3Cr = PoopWidgetStyler.contrastRatio(p.ink3, p.cardBg)
        val brandBtnCr = PoopWidgetStyler.contrastRatio(p.onBrand, p.brandFill)
        val liveBtnCr = PoopWidgetStyler.contrastRatio(p.onLiveFill, p.liveFill)
        val liveTextCr = PoopWidgetStyler.contrastRatio(p.live, p.cardLiveBg)
        val liveOnCardCr = PoopWidgetStyler.contrastRatio(p.live, p.cardBg)

        assertTrue("$label ink/cardBg 对比度过低: $inkCr", inkCr >= 7.0)
        assertTrue("$label ink2/cardBg 对比度过低: $ink2Cr", ink2Cr >= 4.5)
        assertTrue("$label ink3/cardBg 对比度过低: $ink3Cr", ink3Cr >= 4.5)
        assertTrue("$label onBrand/brandFill 对比度过低: $brandBtnCr", brandBtnCr >= 4.5)
        assertTrue("$label onLiveFill/liveFill 对比度过低: $liveBtnCr", liveBtnCr >= 4.5)
        assertTrue("$label live/cardLiveBg 对比度过低: $liveTextCr", liveTextCr >= 4.5)
        assertTrue("$label live/cardBg 对比度过低: $liveOnCardCr", liveOnCardCr >= 4.5)
    }

    @Test
    fun `classic light and dark palettes meet strict contrast`() {
        val light = PoopWidgetStyler.resolveClassicPalette(false)
        val dark = PoopWidgetStyler.resolveClassicPalette(true)
        assertPaletteAccessible("classic-light", light)
        assertPaletteAccessible("classic-dark", dark)
        // 验证经典浅色背景与深色文字严格分离，防止误用混搭
        assertTrue(
            "classic 浅底配深字应清晰可读",
            PoopWidgetStyler.contrastRatio(light.ink, light.cardBg) >= 12.0,
        )
        assertTrue(
            "classic 深底配浅字应清晰可读",
            PoopWidgetStyler.contrastRatio(dark.ink, dark.cardBg) >= 12.0,
        )
        // 验证修复前旧值 #928880 已被提亮，新值 #B0A69E 在深色底上清晰
        assertTrue(
            "classic dark ink3 必须 >= 6.0 保障 10.5sp 小字清晰",
            PoopWidgetStyler.contrastRatio(dark.ink3, dark.cardBg) >= 6.0,
        )
    }

    @Test
    fun `follow_app palettes meet contrast across all paper materials`() {
        val cases = listOf(
            "warm-light" to JSONObject(
                """{"themeMode":"light","tokensLight":{"surface":"#FFFFFF","surface2":"#FFFFFCF6","line":"#E9DDCA","ink":"#2E2622","ink2":"#6B5B4E","ink3":"#756552","brandFill":"#A85F29","brandInk":"#9A5219","brandSoft":"#F7E5D2","live":"#3F7A57","liveSoft":"#E1EDE5"}}""",
            ) to false,
            "warm-dark" to JSONObject(
                """{"themeMode":"dark","tokensDark":{"surface":"#231E1B","surface2":"#2E2925","line":"#352D26","ink":"#ECE4D9","ink2":"#BFB09F","ink3":"#968878","brandFill":"#A85F29","brandInk":"#F09A55","brandSoft":"#3D2717","live":"#4E9A6F","liveSoft":"#182D20"}}""",
            ) to true,
            "cool-dark" to JSONObject(
                """{"themeMode":"dark","tokensDark":{"surface":"#1B2029","surface2":"#232A35","line":"#2D3542","ink":"#E7ECF3","ink2":"#B5BFCE","ink3":"#8E9BAE","brandFill":"#356A8C","brandInk":"#72B1D7","brandSoft":"#172B38","live":"#4E9A6F","liveSoft":"#182D20"}}""",
            ) to true,
            "slate-dark" to JSONObject(
                """{"themeMode":"dark","tokensDark":{"surface":"#162034","surface2":"#1F2B43","line":"#2B3952","ink":"#E6ECF5","ink2":"#B4C0D3","ink3":"#8B9AB3","brandFill":"#45529A","brandInk":"#9DA5D3","brandSoft":"#202332","live":"#4E9A6F","liveSoft":"#182D20"}}""",
            ) to true,
            "oled-dark" to JSONObject(
                """{"themeMode":"dark","tokensDark":{"surface":"#0D0D0D","surface2":"#161616","line":"#262626","ink":"#F0ECE6","ink2":"#BDB5AA","ink3":"#968E83","brandFill":"#A85F29","brandInk":"#F09A55","brandSoft":"#3D2717","live":"#4E9A6F","liveSoft":"#182D20"}}""",
            ) to true,
        )
        for ((pair, isDark) in cases) {
            val (name, appTheme) = pair
            val palette = PoopWidgetStyler.resolveFollowApp(null, appTheme, isDark)
            assertPaletteAccessible("follow_app-$name", palette)
        }
    }

    @Test
    fun `pickHighContrastOnColor selects dark ink on light backgrounds`() {
        val brightYellow = 0xFFFFEB3B.toInt()
        val pastelGreen = 0xFFA5D6A7.toInt()
        val deepBrown = 0xFF1C1917.toInt()

        assertEquals(0xFF1A1613.toInt(), PoopWidgetStyler.pickHighContrastOnColor(brightYellow))
        assertEquals(0xFF1A1613.toInt(), PoopWidgetStyler.pickHighContrastOnColor(pastelGreen))
        assertEquals(0xFFFFFFFF.toInt(), PoopWidgetStyler.pickHighContrastOnColor(deepBrown))
    }

    @Test
    fun `ensureMinContrast boosts dim text on dark background`() {
        val dimText = 0xFF55504B.toInt()
        val darkBg = 0xFF1C1917.toInt()
        val boosted = PoopWidgetStyler.ensureMinContrast(dimText, darkBg, 5.0, preferLight = true)
        assertTrue(
            "提亮后对比度应 >= 5.0，实际=${PoopWidgetStyler.contrastRatio(boosted, darkBg)}",
            PoopWidgetStyler.contrastRatio(boosted, darkBg) >= 5.0,
        )
    }
}
