package com.poopedyet.app.widget

/**
 * 桌面小组件「原地换人」独立任务浮层 Activity。
 *
 * 与 [WidgetConfigActivity] 共用同一套抽屉界面与选择逻辑，但作为独立的 `<activity>`
 * 注册在 `AndroidManifest.xml` 中，显式绑定专属非空 `taskAffinity`
 * （`${applicationId}.widget_float`）与 `launchMode="singleInstance"`：
 *
 * - 彻底替代 `<activity-alias>` + `taskAffinity=""` 在国产 ROM 及 Android 12+ 上的
 *   任务栈归属歧义（此前软件在后台时点击小组件换人，会把整个主 App Task 一并拉起）；
 * - 无论主 App 是在前台、后台还是已被系统回收，点击桌面小组件成员区永远只会在桌面之上
 *   弹出轻盈的底部抽屉，选完或取消后直接回到桌面。
 */
class WidgetFloatConfigActivity : WidgetConfigActivity()
