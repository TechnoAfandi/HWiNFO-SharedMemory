<div align="center">

# HWiNFO Shared Memory

**يخلّي خاصية Shared Memory في HWiNFO64 شغالة على طول، تلقائيًا**<br>
**Keeps HWiNFO64's Shared Memory Support switched on, automatically**

[![Release](https://img.shields.io/github/v/release/TechnoAfandi/HWiNFO-SharedMemory?style=for-the-badge&color=f97316)](https://github.com/TechnoAfandi/HWiNFO-SharedMemory/releases/latest)
[![Downloads](https://img.shields.io/github/downloads/TechnoAfandi/HWiNFO-SharedMemory/total?style=for-the-badge&color=eab308)](https://github.com/TechnoAfandi/HWiNFO-SharedMemory/releases)
[![Build](https://img.shields.io/github/actions/workflow/status/TechnoAfandi/HWiNFO-SharedMemory/build.yml?style=for-the-badge)](https://github.com/TechnoAfandi/HWiNFO-SharedMemory/actions)
[![License](https://img.shields.io/github/license/TechnoAfandi/HWiNFO-SharedMemory?style=for-the-badge&color=22c55e)](LICENSE)

[**⬇️ تحميل / Download**](https://github.com/TechnoAfandi/HWiNFO-SharedMemory/releases/latest) · [العربية](#العربية) · [English](#english)

<img src="docs/screenshot.png" alt="The app window: a 12-hour dial, the renewal schedule and recent activity" width="760">

</div>

---

<div dir="rtl">

## العربية

برامج الـ overlay وويدجت سطح المكتب وشاشات الـ LCD تقرأ حساسات الجهاز من خاصية **Shared Memory Support** في HWiNFO64. النسخة المجانية من HWiNFO64 تقفل الخاصية دي بعد 12 ساعة. البرنامج ده يقفلها ويشغّلها تاني كل كام ساعة من نافذة إعدادات HWiNFO نفسها، فالبرامج تفضل شغالة.

### ✨ المميزات

- يجدّد الخاصية كل 1 إلى 11 ساعة (6 افتراضيًا)، وبعد دقيقة من تسجيل الدخول.
- يعرض الوقت المتبقي من الـ 12 ساعة وموعد التجديد الجاي.
- يقدر يدوّر على تحديثات HWiNFO يوميًا ويثبّتها بـ winget.
- يشتغل مع ويندوز، مخفي في شريط المهام.
- ملف واحد، بدون أي تثبيت.

التجديد والتحديثات بتشتغل من Task Scheduler، فتكمل حتى لو قفلت البرنامج.

### 📋 المتطلبات

- ويندوز 10 أو 11، 64 بت.
- HWiNFO64 مثبّت (مش النسخة المحمولة) في `C:\Program Files\HWiNFO64`.
- حساب مسؤول (Administrator).
- winget، لتحديثات HWiNFO فقط.

### 📥 البداية

1. حمّل **`HWiNFO-SharedMemory.exe`** من صفحة [**الإصدارات (Releases)**](https://github.com/TechnoAfandi/HWiNFO-SharedMemory/releases/latest) وحطّه في المكان اللي هيفضل فيه.
2. شغّل HWiNFO64 مع نافذة الحساسات (Sensors).
3. افتح البرنامج وفعّل **Renew automatically**.

> [!NOTE]
> البرنامج غير موقّع رقميًا، فممكن تظهر لك رسالة Windows SmartScreen. اضغط **More info** ثم **Run anyway**، أو [ابنِه بنفسك](#build-from-source).

> [!IMPORTANT]
> حد الـ 12 ساعة فرق مقصود بين النسخة المجانية وHWiNFO64 Pro. لو بتعتمد على الخاصية دي، فكّر في [شراء Pro](https://www.hwinfo.com/licenses/) لدعم المطوّر. المشروع مستقل وغير تابع لـ REALiX.

</div>

---

## English

A small Windows tray app that keeps the **Shared Memory Support** option in HWiNFO64 switched on, so programs that read its sensors (overlays, desktop widgets, LCD panels) keep working.

The free version of HWiNFO64 turns this option off after 12 hours. This app switches it off and on again for you every few hours, through HWiNFO's own settings window.

### Features

- Renews shared memory every 1 to 11 hours (6 by default) and 1 minute after you sign in
- Shows how much of the 12 hours is left and when the next renewal is due
- Can check for HWiNFO updates daily and install them with winget
- Can start with Windows, hidden in the tray
- One file, with nothing else to install

Renewals and updates run from Windows Task Scheduler, so they continue when the app is closed.

### Requirements

- 64-bit Windows 10 or 11
- HWiNFO64, installed (not portable) in `C:\Program Files\HWiNFO64`
- An administrator account
- winget, for HWiNFO updates only

Tested with HWiNFO64 8.70 on Windows 11.

### Get started

1. Download `HWiNFO-SharedMemory.exe` from the Releases page and put it where you want to keep it.
2. Start HWiNFO64 with its Sensors window.
3. Open the app and switch on **Renew automatically**.

The app isn't code-signed, so Windows SmartScreen may warn you the first time. You can [build it yourself](#build-from-source) instead.

If you move the file later, switch **Start with Windows** off and on again.

### How it works

- HWiNFO has no command for this option, so the app opens HWiNFO's settings window and uses its controls. The window may appear for a moment.
- Programs reading shared memory see a gap of a few seconds during a renewal.
- If HWiNFO was started with the option off, it has to restart once before sharing begins. The app does this for you.
- HWiNFO runs as administrator, so changes need administrator rights and Windows may ask for permission. The scheduled tasks run a script stored in `C:\Program Files\HWiNFO-SharedMemory`, where other programs can't change it without those rights.
- An update closes HWiNFO, which stops any sensor logging, then installs the new version, checks its publisher signature and starts it again.

### If something goes wrong

The reason is listed under **Recent activity**, and in `C:\Program Files\HWiNFO-SharedMemory\renew.log`.

| Message | What to do |
| --- | --- |
| HWiNFO64 is not running | Start HWiNFO64, then select **Renew now**. |
| Timed out waiting for the HWiNFO Sensors window | Open HWiNFO's Sensors window. |
| The HWiNFO Main Settings window is already open | Close that window and try again. |
| The Shared Memory checkbox did not change, or other timeouts after a HWiNFO update | HWiNFO's settings window may have changed. Open an issue with your HWiNFO version. |

### Uninstall

Right-click the tray icon, choose **Uninstall...**, then delete the file. This removes the scheduled tasks, start-up entry, log and settings. HWiNFO stays installed.

### Build from source

The build uses the C# compiler included in Windows, so there is nothing to install:

```powershell
powershell -ExecutionPolicy Bypass -File .\build.ps1
```

The result is `dist\HWiNFO-SharedMemory.exe`.

| File | Purpose |
| --- | --- |
| `src/Program.cs` | Window logic, tray icon and running the script as administrator |
| `src/MainWindow.xaml` | Layout and colours |
| `src/HWiNFO-SharedMemory.ps1` | Renewals, updates and scheduled tasks. Also works on its own from PowerShell |

Pushing a tag such as `v1.0.0` builds the app on GitHub and attaches it to a new release.

### About the 12-hour limit

The limit is a deliberate difference between the free version and HWiNFO64 Pro. If you rely on shared memory, consider [buying Pro](https://www.hwinfo.com/licenses/), which supports its developer. Check that your use follows the HWiNFO licence.

This is an independent project. It isn't affiliated with or endorsed by REALiX, and it doesn't include or modify any HWiNFO files. HWiNFO is a trademark of its owner.

### Licence

[MIT](LICENSE)

---

<div align="center">

Made by **[Techno Afandi](https://technoafandi.com/)** · [All projects](https://github.technoafandi.com/)

</div>
