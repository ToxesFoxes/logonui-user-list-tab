# Sign-in Screen: Tab Through Users

A [Windhawk](https://windhawk.net) mod that restores Windows 10 keyboard navigation for the user list on the Windows 11 sign-in screen. With it, Tab stops on every user tile again.

![Tab moving between user tiles on the sign-in screen](demo.gif)

## The problem

On the Windows 11 sign-in and lock screen, the list of accounts in the bottom-left corner is a single Tab stop. Tab lands on the top user and then jumps straight to the next control. To reach any other account, you have to Tab into the list, press the Down arrow and then press Enter.

Windows 10 let Tab walk through the users one by one. This mod brings that back, and Shift+Tab walks back the same way.

It works wherever `LogonUI.exe` shows the user list:

- the first sign-in after boot;
- **Switch user**;
- the lock screen (Win+L).

## Installation

### 1. Allow Windhawk into `LogonUI.exe`

`LogonUI.exe` is a critical system process, so Windhawk doesn't inject into it by default. Open **Windhawk → Settings → Advanced settings → More advanced settings**, add `LogonUI.exe` to the **Process inclusion list**, and save.

> [!NOTE]
> Don't turn off **Exclude critical system processes** for this. That would load the Windhawk engine into every critical system process, while the inclusion list adds only `LogonUI.exe`.

### 2. Install the mod

**Option A: through the Windhawk editor**

1. In Windhawk, click **Create a New Mod**.
2. Replace the template with the contents of [`logonui-user-list-tab.wh.cpp`](logonui-user-list-tab.wh.cpp).
3. Click **Compile Mod**, then **Exit Editing Mode**.

**Option B: with the script**

From an elevated PowerShell in the repository folder:

```powershell
powershell -ExecutionPolicy Bypass -File .\install.ps1
```

The script builds the mod with Windhawk's bundled compiler and registers it. It also adds `LogonUI.exe` to the process inclusion list and restarts the Windhawk service. To remove the mod, run it again with `-Uninstall`.

### 3. Try it

Press Win+L, open the password prompt and press Tab.

## How it works

The user list is `LogonUX.UsersListView`, a XAML `ListView` from `Windows.UI.Logon.dll` (`UsersListUserControl.xaml`). A `ListView` defaults to `TabNavigation="Once"`, so Tab enters the list once and the arrow keys move inside it. The mod sets `TabNavigation` to `Local` on every such list.

| Step | What the mod does |
|---|---|
| Find the UI thread | Looks for the `LogonUI Logon Window` of the current `LogonUI.exe` |
| Get onto that thread | Runs a scan there through a temporary thread-scoped `WH_CALLWNDPROC` hook |
| Keep the fix applied | Every 500 ms, a thread of the mod runs that scan: it walks the XAML tree from `Window.Current` and fixes any `UsersListView` that isn't `Local` yet |

Nothing of the mod stays scheduled on LogonUI's thread between scans, so disabling or updating the mod while the PC is locked is safe. Repeating the scan also handles two more cases:

- LogonUI recreating the list;
- a `LogonUI.exe` that started before the Windhawk service, as happens on the first sign-in after boot.

In testing, the list was fixed about a second after the sign-in screen appeared.

> [!TIP]
> XAML Diagnostics (`InitializeXamlDiagnosticsEx`) is the usual way to watch a XAML tree from a mod. It reports success in `LogonUI.exe` but never loads the tree-watcher DLL there, which is why this mod walks the tree itself.

## Compatibility

Tested on Windows 11 25H2 (build 26200) with Windhawk 1.7.3, using local accounts signed in with passwords.

If a Windows update renames `LogonUX.UsersListView` or the `LogonUI Logon Window` class, the mod stops working: Tab goes back to the stock behavior and nothing breaks. Windhawk's mod log shows `Found the sign-in window` and `UsersListView: TabNavigation … -> Local` when it works.

## Recovery

The mod only changes one property of one list. If the sign-in screen ever misbehaves, sign in with the mouse, or boot into Safe Mode, where Windhawk does not run, and disable the mod.

## License

[MIT](LICENSE)
