import AxeBuilder from '@axe-core/playwright';
import { expect, test } from '@playwright/test';
import type { CDPSession, Page } from '@playwright/test';

// Passkeys in a real browser (spec-patch-20), run by bin/run-browser-smoke.sh against the deployed app.
// The passkeys come from Chromium's software authenticator, so this does not replace a test with a real
// phone. The runner makes TEST_PASSKEY_BROWSER and a setup link for them, and removes both afterwards.
// The link's value must never appear in the output: compare it only through leaks().

const env = (n: string) => process.env[n] ?? '';
const url = (path: string) => new URL(path, env('ROAD_APP_URL').replace(/\/?$/, '/')).toString();
const LINK = env('TEST_SETUP_LINK_VALUE');
const PERSON = env('TEST_PASSKEY_SUBJECT');

async function openLink(page: Page) {
  // A new page load, as when the link is opened from a message.
  await page.goto('about:blank');
  await page.goto(url(`setup#${LINK}`)).catch(() => { throw new Error('the setup link did not open'); });
}

const leaks = (page: Page) => page.evaluate((value) =>
  [window.location.href, document.body.innerText, JSON.stringify(localStorage), JSON.stringify(sessionStorage), JSON.stringify(history.state)]
    .some((text) => (text ?? '').includes(value)), LINK);

async function addDevice(cdp: CDPSession): Promise<string> {
  const { authenticatorId } = await cdp.send('WebAuthn.addVirtualAuthenticator', {
    options: {
      protocol: 'ctap2', transport: 'internal', hasResidentKey: true, hasUserVerification: true,
      isUserVerified: true, automaticPresenceSimulation: true
    }
  });
  return authenticatorId;
}

async function openMenu(page: Page, item: string) {
  await page.getByRole('button', { name: /Account menu/ }).click();
  await page.getByRole('menuitem', { name: item }).click();
}

const passkeyButton = (page: Page) => page.getByRole('button', { name: 'Sign in with a passkey' });
const atHome = (page: Page) => expect(page.getByRole('heading', { level: 1 })).toContainText(/Good (morning|afternoon|evening)/);

test.describe('Passkeys', () => {
  test.skip(!LINK, 'passkeys are not on in this environment');

  test('set up from a link, sign in, add and remove', async ({ page }) => {
    test.setTimeout(120_000);
    const cdp = await page.context().newCDPSession(page);
    await cdp.send('WebAuthn.enable');
    const first = await addDevice(cdp);
    const rows = page.locator('[data-testid^="passkey-"]');

    await test.step('someone else is signed in, and opening the link creates nothing', async () => {
      await page.goto(url('login'));
      await page.getByLabel('User name').fill(env('TEST_LOGIN_USERNAME'));
      await page.getByLabel('Password').fill(env('TEST_LOGIN_PASSWORD'));
      await page.getByRole('button', { name: 'Sign in', exact: true }).click();
      await atHome(page);

      await openLink(page);
      await expect(page.getByText(PERSON)).toBeVisible();
      await expect(page.getByRole('button', { name: 'Create a passkey' })).toBeVisible();
      expect(await leaks(page), 'the page kept the link where it can be read').toBe(false);
      expect((await cdp.send('WebAuthn.getCredentials', { authenticatorId: first })).credentials).toHaveLength(0);
      const bad = (await new AxeBuilder({ page }).analyze()).violations.filter((v) => v.impact === 'serious' || v.impact === 'critical');
      expect(bad.map((v) => v.id)).toEqual([]);
    });

    await test.step('creating the passkey signs in the person the link is for', async () => {
      await page.getByRole('button', { name: 'Create a passkey' }).click();
      await atHome(page);
      await expect(page.getByRole('button', { name: /Account menu/ })).toContainText(PERSON);
      await openMenu(page, 'My passkeys');
      await expect(rows).toHaveCount(1);
      await expect(rows).toContainText('Not used to sign in yet');
    });

    await test.step('the same device cannot be added twice', async () => {
      await page.getByRole('button', { name: 'Add a passkey' }).click();
      await expect(page.getByText('This device already has a passkey for this account.')).toBeVisible();
      await expect(rows).toHaveCount(1);
    });

    await test.step('sign out, and sign in with the passkey', async () => {
      await openMenu(page, 'Sign out');
      await passkeyButton(page).click();
      await atHome(page);
      await openMenu(page, 'My passkeys');
      await expect(rows).toContainText('Last used');
    });

    await test.step('add a second device with a name, then remove it', async () => {
      await cdp.send('WebAuthn.removeVirtualAuthenticator', { authenticatorId: first });
      await addDevice(cdp);
      await page.getByLabel('Name for a new passkey').fill('Second device');
      await page.getByRole('button', { name: 'Add a passkey' }).click();
      await expect(page.getByText('Added "Second device".')).toBeVisible();
      await expect(rows).toHaveCount(2);

      page.once('dialog', (d) => void d.accept());
      await page.getByRole('button', { name: 'Remove Second device' }).click();
      await expect(page.getByText(/^Removed "Second device"\./)).toBeVisible();
      await expect(rows).toHaveCount(1);
    });

    await test.step('the removed passkey does not sign in', async () => {
      await openMenu(page, 'Sign out');
      await passkeyButton(page).click();
      await expect(page.getByRole('alert')).toContainText('The passkey was not accepted.');
      await expect(page).toHaveURL(/\/login$/);
    });

    await test.step('the used link is refused', async () => {
      await openLink(page);
      await expect(page.getByRole('alert')).toContainText('expired or has already been used');
      await expect(page.getByRole('button', { name: 'Create a passkey' })).toHaveCount(0);
    });
  });

  test('removing the only passkey says how to get back in', async ({ page }) => {
    // The list is mocked, so that no passkey is needed.
    const scope = 'session.me.read road.passkey.self_serve';
    const only = { passkey_id: 1, name: 'iPhone', created_at: '2026-12-25T09:00:00.000Z', last_used_at: null };
    await page.addInitScript(() => window.sessionStorage.setItem('auth_token', 'mocked'));
    await page.route('**/api/v1/session/me/', (r) => r.fulfill({ json: { principal: PERSON, scope } }));
    await page.route('**/api/v1/passkeys/', (r) => r.fulfill({ json: { passkeys: [only] } }));
    for (const password of [true, false]) {
      await page.route('**/jwt-auth/methods', (r) => r.fulfill({ json: { password, passkey: true } }));
      const answered = page.waitForResponse('**/jwt-auth/methods');
      await page.goto(url('passkeys'));
      await answered;
      await expect(page.getByRole('button', { name: 'Remove iPhone' })).toBeVisible();
      const text = new Promise<string>((resolve) => {
        page.once('dialog', (d) => { resolve(d.message()); void d.dismiss(); });
      });
      await page.getByRole('button', { name: 'Remove iPhone' }).click();
      expect(await text).toContain('It is your only passkey.');
      expect((await text).includes('your password')).toBe(password);
      expect(await text).toContain('a new setup link from your administrator');
    }
  });

  test('sign-in page: password off, a cancelled prompt, and no answer from the API', async ({ page }) => {
    await page.addInitScript(() => {
      navigator.credentials.get = () => Promise.reject(new DOMException('cancelled', 'NotAllowedError'));
    });
    await page.route('**/jwt-auth/methods', (r) => r.fulfill({ json: { password: false, passkey: true } }));
    await page.goto(url('login'));
    await expect(passkeyButton(page)).toBeVisible();
    await expect(page.getByText('ask your administrator for a setup link')).toBeVisible();
    await expect(page.getByLabel('Password')).toHaveCount(0);
    await passkeyButton(page).click();
    await expect(page.getByRole('status')).toContainText('No passkey was used. You can try again.');
    await expect(page.getByRole('alert')).toHaveCount(0);
    await expect(passkeyButton(page)).toBeEnabled();

    await page.route('**/jwt-auth/methods', (r) => r.abort());
    await page.reload();
    await expect(page.getByLabel('Password')).toBeVisible();
    await expect(passkeyButton(page)).toHaveCount(0);
  });

  test('a browser without passkeys is told so and can use a password', async ({ page }) => {
    await page.addInitScript(() => { delete (window as { PublicKeyCredential?: unknown }).PublicKeyCredential; });
    await page.goto(url('login'));
    await expect(page.getByText('This browser does not support passkeys.')).toBeVisible();
    await expect(page.getByLabel('Password')).toBeVisible();
    await expect(passkeyButton(page)).toHaveCount(0);
  });
});
