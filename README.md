# Onward for Mac

A job-search app with its own browser inside the window. Your AI (Claude, Codex or another app that supports MCP) works in that browser while you watch: it finds jobs, shortlists them against your resume, makes a resume for each job and fills in applications. Onward asks you before it presses a button that applies or sends.

This is an early version. No real application has been sent with it from start to finish yet, so check each form yourself.

## Install

You need macOS 15 or later.

1. Install Apple's command line tools, version 16 or later. Skip this if you have Xcode 16 or later.

   ```bash
   xcode-select --install
   ```

2. Download the code.

   ```bash
   git clone https://github.com/iexcalibur/onward.git
   ```

3. Build and install it. The first build takes a few minutes.

   ```bash
   cd onward && ./scripts/build-app.sh
   ```

4. Open it.

   ```bash
   open ~/Applications/Onward.app
   ```

The app is built on your own Mac, so there is no download warning to get past.

## Connect Claude

Install Onward first. You need to do this only once.

### Claude Code

```bash
claude mcp add --scope user onward -- "$HOME/Applications/Onward.app/Contents/MacOS/onward-mcp"
```

Check it. `onward` should be in the list. If it says "Not checked", run `claude` once in that folder and trust it.

```bash
claude mcp list
```

Then start a new Claude Code session.

### Claude desktop app

1. In Claude, open **Settings → Developer → Edit Config**. This shows the file `claude_desktop_config.json`.
2. Add Onward to it. Replace `YOUR_NAME` with your Mac user name (run `whoami` to see it). If the file already has `mcpServers`, add only the `onward` line inside it.

   ```json
   {
     "mcpServers": {
       "onward": { "command": "/Users/YOUR_NAME/Applications/Onward.app/Contents/MacOS/onward-mcp", "args": [] }
     }
   }
   ```

3. Quit Claude completely and open it again.

Onward's **Connect AI** screen shows the same text with your user name already filled in.

### Codex (GPT)

```bash
codex mcp add onward -- "$HOME/Applications/Onward.app/Contents/MacOS/onward-mcp"
```

## First use

1. In Onward, open **Resumes** and add your resume. A one-column PDF works best.
2. In **Browser**, sign in to a job site such as Wellfound. Do this yourself; the AI never types passwords.
3. In a new chat with your AI, ask:

   > Use Onward to find Senior AI Engineer jobs in India on Wellfound and shortlist the ones that match my resume. Don't apply.

4. Look at the shortlist under **Jobs**. When you want to apply, ask for one job at a time, and answer **Allow once** or **Don't** in Onward.

Job sites have their own rules about automated use. Check them before you use Onward with your account.

## Update or remove

To update, quit Onward and run this in the `onward` folder:

```bash
git pull && ./scripts/build-app.sh
```

To remove the app and disconnect Claude Code:

```bash
rm -rf ~/Applications/Onward.app && claude mcp remove --scope user onward
```

Your jobs, resumes and answers stay in `~/Library/Application Support/Onward`. Delete that folder too if you no longer want them.

## How it works

- **Any AI:** Onward has no AI of its own. Every AI app that can run a local MCP server gets the same tools. The Connect AI screen has the setup for each.
- **You do:** sign in, security checks, passwords, ID numbers, and the yes for any button that applies or sends.
- **The AI does:** reads your resume, collects job lists, reads and shortlists jobs, makes a resume for one job, fills forms, asks you for missing facts, and records each application.
- **Kept on this Mac:** `~/Library/Application Support/Onward`. What the AI reads through Onward is sent to that AI.

A tailored resume is checked against your own (`Tailor.swift`): names, employers, titles, dates, numbers, skills and named tools must be there already. It cannot judge every wording, so read the PDF before it is sent.

The PDF copies the look of your own (`ResumeStyle.swift`): font, sizes, margins, heading lines, bold phrases, links and section order. It follows one-column PDF resumes; columns, photos and tables are not copied, and a Word resume gets the default look.

## Parts

`Browser.swift` is the browser (from Friday). `LobsterScripts.swift` is the extraction layer (made by `scripts/import-lobster.mjs`). `PageScript.swift` numbers and presses controls. `ActionGuard.swift` decides what needs your yes; it works from button names and forms, so an oddly named button can slip past it. `Agent.swift` runs the tools. `Sources/OnwardMCP` is the MCP server.

## Checks

Build with `./scripts/build-app.sh --only-build`. Then `swift test`, `python3 checks/run.py` (browser) and `python3 checks/run.py work` (resumes and applications), which can run at the same time. They run a separate copy with its own data. `python3 checks/run.py ask` waits for your answer in that copy.

Not done: a real application sent from start to finish, a run on an Intel Mac, and Apple's approval (notarization) for sharing a ready-made app.
