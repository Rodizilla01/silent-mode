# Silent Mode

Stop background jobs from popping up Command Prompt, PowerShell and Python windows on Windows. Your work isn't interrupted, and the jobs keep running.

If you run scheduled scripts with Windows Task Scheduler (bots, scrapers, data refreshes, backups), every run flashes a console window. It steals focus while you type. Silent Mode fixes that with one click, and puts everything back with another.

![The Silent Mode window, with sample job names](screenshot.png)

## What it does

| Button | Effect |
|---|---|
| **Silent ON** | Your jobs keep running, but hidden. Each job is started through Windows' own `conhost.exe --headless`. |
| **Silent OFF** | Every job goes back exactly as it was. |
| **Pause jobs** | Stops new runs from starting. Runs already going finish normally. |
| **Continue jobs** | Turns jobs back on, and starts once any job that missed its run while paused. |

The window shows how many jobs are hidden or paused, and which can still pop up.

## Which jobs it touches

Only jobs that meet all three conditions:
- They're your own: in the top level of Task Scheduler and run as your user.
- They start a console program: a `.cmd` or `.bat` file, `cmd`, `powershell`, `pwsh`, `python`, `py`, `node` or `bash`.
- If you pass `-Match`, their command line contains that text.

Microsoft's tasks, other apps' tasks in subfolders, SYSTEM and service tasks, and GUI apps (OneDrive, Zoom...) are never changed.

## Install

1. Download or clone this repo into any folder.
2. Double-click **`Silent Mode.cmd`**.

No install, no admin rights, nothing to download. It uses only what ships with Windows 10 and 11.

Command line:

```powershell
powershell -ExecutionPolicy Bypass -File .\silent-mode.ps1 -Mode status   # on | off | pause | continue | status
powershell -ExecutionPolicy Bypass -File .\silent-mode.ps1 -Mode on -Match 'my-bots'  # only jobs whose command contains my-bots
```

## Safe to undo

- Before changing a job, it saves the job's original command to `silent-mode-state.json` next to the script. **Silent OFF** restores from that file.
- Keep the file until you've turned Silent Mode off.
- Run **Silent ON** again after you add new jobs.

## Limits

- It only covers Windows Task Scheduler jobs. A window that a script opens itself (for example `start cmd`) can still appear.
- If a job needs to show a prompt or wait for a keypress, it can't do that while hidden. Turn Silent Mode off for that job.
- Pause doesn't stop runs that have already started.
- Requires Windows 10 1809 or later, because older versions don't have `conhost --headless`.

## License

MIT
