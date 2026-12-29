# Cairn 0.8.0-beta.7

This release is about keeping your accounts safe. Cairn asks providers for less.

## What changed

- **Slower, steadier refreshes.** Each provider has its own pace: Claude every 10 minutes, Cursor, Copilot, and Muse every 15, Antigravity every 20, Kagi every hour, and everything else every 5. Accounts no longer all ask in the same second.
- **Refresh can't be mashed.** Pressing Refresh or ⌘R sends at most one request a minute per account, and it reads usage only. Extra details such as plan names and credits stay on their hourly schedule. If a provider has refused an account's sign-in, Refresh waits instead of asking again.
- **Request identity.** Claude, ChatGPT, Copilot, and Grok use the request identities of OpenUsage `v0.8.0-beta.8`.
- **Claude Reset Grants is off by default.** Reading and claiming reset grants has to use Claude Code's identity, which Anthropic may not allow. You can turn it on under Settings, Claude.
- **Antigravity asks first.** Adding an Antigravity account now shows a short warning before anything opens. Cairn sends one request per read and no longer tries a second server.
- **Notices on sign-in.** The sign-in step for each provider now says when Cairn signs in the same way the vendor's own app does, and that the provider may not allow it.
- **Safer connections.** Requests that carry a sign-in no longer follow a redirect to another site. Devin only talks to Codeium, Windsurf, and Devin servers. Kiro asks for one permission instead of three.
- **Cleaner look.** Success messages such as "Copied" now show in green instead of blue. The back button and Settings tabs follow your Mac's accent color. Error messages line up with their icon and stay readable with Increase Contrast, the numbered dots on the reset timeline are easier to read on orange, and the token breakdown keeps its lighter segments visible. The usage total scales with your text size.
- **Tidier layout.** Settings and Accounts share the same header height, the footer buttons are a little larger and easier to click, the "Needs Attention" heading lines up with its warning icon, and cards use the same rounded corners everywhere. The sign-in screen keeps long provider names clear of the close button.
- **iPhone and iPad.** The usage ring no longer shows a stray dot at 0%, the medium widget fits all five bars without clipping, and summary cards keep a thin outline when Reduce Transparency or Increase Contrast is on.

## What you need to do

1. **Sign in again to any Claude, Codex, Grok, or Kiro account you imported from OpenUsage** (Kiro accounts that use Google or GitHub; Builder ID accounts are fine). These providers rotate their sign-in tokens, so two apps sharing one login can log each other out. Cairn now imports only the account's name, not the login. Open the account and choose Sign In Again. The import summary tells you how many accounts need this.
2. **Think about Antigravity.** Google has limited accounts for this before. Use an account you can afford to lose, or skip adding it.
3. **Optional:** turn on Claude Reset Grants in Settings if you want the reset row back and accept that Anthropic may not allow it.

If you add accounts normally, nothing else changes.
