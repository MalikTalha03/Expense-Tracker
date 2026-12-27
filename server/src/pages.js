const page = (title, body, csp = "default-src 'none'; style-src 'unsafe-inline'", extraHeaders = {}) =>
  new Response(
    `<!doctype html><html lang="en"><head><meta charset="utf-8">
<meta name="viewport" content="width=device-width,initial-scale=1"><title>${title}</title>
<style>:root{color-scheme:light dark}body{font:17px/1.6 system-ui,sans-serif;max-width:40rem;margin:0 auto;padding:2rem 1.25rem}
h1{line-height:1.2}h2{margin-top:2rem}a{color:#0b7a6b}@media(prefers-color-scheme:dark){a{color:#84d6c6}}</style>
</head><body>${body}</body></html>`,
    {
      headers: {
        'Content-Type': 'text/html; charset=utf-8',
        'Content-Security-Policy': `${csp}; base-uri 'none'; frame-ancestors 'none'`,
        'X-Content-Type-Options': 'nosniff',
        ...extraHeaders,
      },
    },
  );

export const homePage = () =>
  page(
    'ExpenseMate',
    `<h1>ExpenseMate</h1><p>A simple expense and budget tracker for Android, with optional backup.</p>
<p><a href="/privacy">Privacy policy</a><br><a href="/delete-account">Delete your account</a></p>`,
  );

export const privacyPage = () =>
  page(
    'ExpenseMate privacy policy',
    `<h1>ExpenseMate privacy policy</h1><p>Last updated: 27 December 2026</p>
<h2>Without an account</h2>
<p>Your transactions, categories and budgets are saved on your phone. ExpenseMate does not send them to us.
If Android's own backup is turned on, your phone may include app data in the backup it keeps in your Google account.</p>
<h2>If you sign in to back up</h2>
<p>Signing in is optional. When you do, we store:</p>
<ul><li>your Google account's ID number, to know which backup is yours. We do not store your name, email address or photo;</li>
<li>a copy of your transactions, notes, categories, budgets and currency;</li>
<li>when each backup was made, and a random ID for the phone that made it.</li></ul>
<p>Backups travel over an encrypted connection and are stored on Cloudflare, our hosting provider, which encrypts
stored data. They are not end-to-end encrypted, which means the developer could technically access them. We use them
only to give your data back to you. We do not sell or share them, and the app has no ads or tracking.</p>
<p>Cloudflare processes your IP address to deliver requests and to limit abuse.</p>
<h2>How long we keep it</h2>
<p>We keep up to your 7 most recent daily backups until you delete your account. Signing out stops new backups but keeps
the existing ones so you can restore them.</p>
<h2>Deleting your data</h2>
<p>In the app, open Settings, then Backup, then Delete account. Or use
<a href="/delete-account">this page</a>. Your backups are removed from our database right away, and from our hosting
provider's recovery copies within 30 days. Data on your phone stays there until you delete it or uninstall the app.</p>
<h2>Contact</h2><p>Use the developer contact shown on ExpenseMate's Google Play page.</p>`,
  );

export const deletePage = (clientId) => {
  const nonce = crypto.randomUUID();
  return page(
    'Delete your ExpenseMate account',
    `<h1>Delete your ExpenseMate account</h1>
<p>This permanently deletes your ExpenseMate account and all its backups. It can't be undone.
Data on your phone is not affected.</p>
<p><label><input type="checkbox" id="sure"> I understand that my backups will be deleted</label></p>
<div id="button" hidden></div><p id="status" role="status"></p>
<script nonce="${nonce}" src="https://accounts.google.com/gsi/client"></script>
<script nonce="${nonce}">
const status = document.getElementById('status'), button = document.getElementById('button');
const sure = document.getElementById('sure');
sure.onchange = () => { button.hidden = !sure.checked; };
google.accounts.id.initialize({ client_id: ${JSON.stringify(clientId)}, callback: async ({ credential }) => {
  if (!sure.checked) return;
  status.textContent = 'Deleting…';
  try {
    const r = await fetch('/v1/delete-account', { method: 'POST', body: JSON.stringify({ idToken: credential }) });
    if (!r.ok) throw 0;
    button.hidden = true;
    status.textContent = 'Done. Your ExpenseMate account and backups are deleted.';
  } catch { status.textContent = "That didn't work and nothing was confirmed as deleted. Please try again."; }
} });
google.accounts.id.renderButton(button, { text: 'continue_with', size: 'large' });
</script>`,
    `default-src 'none'; script-src 'nonce-${nonce}' https://accounts.google.com/gsi/client; frame-src https://accounts.google.com/gsi/; connect-src 'self' https://accounts.google.com/gsi/; style-src 'unsafe-inline' https://accounts.google.com/gsi/style; img-src https:`,
    { 'Cross-Origin-Opener-Policy': 'same-origin-allow-popups', 'Referrer-Policy': 'strict-origin-when-cross-origin' },
  );
};
