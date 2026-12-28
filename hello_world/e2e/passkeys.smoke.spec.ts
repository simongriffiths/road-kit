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

// Email may be on or off in the environment, so a test that depends on it answers for the API.
const mockMethods = (page: Page, email: boolean) =>
  page.route('**/jwt-auth/methods', (r) => r.fulfill({ json: { password: false, passkey: true, email } }));

async function expectAccessible(page: Page) {
  const bad = (await new AxeBuilder({ page }).analyze()).violations.filter((v) => v.impact === 'serious' || v.impact === 'critical');
  expect(bad.map((v) => v.id)).toEqual([]);
  expect(await page.evaluate(() => document.documentElement.scrollWidth > document.documentElement.clientWidth), 'sideways scroll').toBe(false);
}

// The first step of adding a passkey, with one the device already holds.
async function startAdding(page: Page) {
  await page.getByRole('button', { name: 'Add a passkey' }).click();
  const dialog = page.getByRole('dialog', { name: 'Add a passkey' });
  await dialog.getByRole('button', { name: 'Confirm with a passkey' }).click();
  await expect(dialog.getByRole('button', { name: 'Create passkey' })).toBeFocused();
  return dialog;
}

// A signed-in person whose list, and what they can confirm with, are mocked, so that no passkey is needed.
const only = { passkey_id: 1, name: 'iPhone', created_at: '2026-12-25T09:00:00.000Z', last_used_at: null };
async function mockPasskeys(page: Page, canConfirm: { passkey: boolean; password: boolean }) {
  await page.addInitScript(() => window.sessionStorage.setItem('auth_token', 'mocked'));
  await page.route('**/api/v1/session/me/', (r) => r.fulfill({ json: { principal: PERSON, scope: 'session.me.read road.passkey.self_serve' } }));
  await page.route('**/api/v1/passkeys/', (r) => r.fulfill({ json: { passkeys: canConfirm.passkey ? [only] : [] } }));
  await page.route('**/api/v1/passkeys/confirm/', (r) => r.fulfill({ json: {
    passkey: canConfirm.passkey ? { challenge: 'AAAA', domain: new URL(url('')).hostname, credential_ids: ['AAAA'] } : null,
    password: canConfirm.password, expires_in: 300
  } }));
}
const refusedAnswer = { contract_version: 'x', decision: 'rejected', audit_id: 1,
  rejections: [{ rule_id: 'CONFIRMATION_REFUSED', message: 'We could not confirm that it is you. Try again.', retryable: true }] };
const acceptedAnswer = { contract_version: 'x', decision: 'accepted', audit_id: 1, result: {} };

const passkeyButton = (page: Page) => page.getByRole('button', { name: 'Sign in with a passkey' });
// A person with no todos sees the welcome instead of the greeting.
const atHome = (page: Page) => expect(page.getByRole('heading', { level: 1 })).toContainText(/Good (morning|afternoon|evening)|Welcome to/);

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
      await expectAccessible(page);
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
      const dialog = await startAdding(page);
      await expectAccessible(page);
      await dialog.getByRole('button', { name: 'Create passkey' }).click();
      await expect(dialog.getByText('This device already has a passkey for this account.')).toBeVisible();
      await dialog.getByRole('button', { name: 'Cancel' }).click();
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
      await page.getByLabel('Name for a new passkey').fill('Second device');
      const dialog = await startAdding(page);
      await cdp.send('WebAuthn.removeVirtualAuthenticator', { authenticatorId: first });
      await addDevice(cdp);
      await dialog.getByRole('button', { name: 'Create passkey' }).click();
      await expect(page.getByText('Added "Second device".')).toBeVisible();
      await expect(rows).toHaveCount(2);

      await page.getByRole('button', { name: 'Remove Second device' }).click();
      await page.getByRole('dialog', { name: 'Remove "Second device"?' }).getByRole('button', { name: 'Confirm and remove' }).click();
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
    await mockPasskeys(page, { passkey: true, password: false });
    for (const password of [true, false]) {
      await page.route('**/jwt-auth/methods', (r) => r.fulfill({ json: { password, passkey: true, email: false } }));
      const answered = page.waitForResponse('**/jwt-auth/methods');
      await page.goto(url('passkeys'));
      await answered;
      await expect(page.getByRole('button', { name: 'Remove iPhone' })).toBeVisible();
      await page.getByRole('button', { name: 'Remove iPhone' }).click();
      const dialog = page.getByRole('dialog', { name: 'Remove "iPhone"?' });
      await expect(dialog).toContainText('It is your only passkey.');
      const text = await dialog.innerText();
      expect(text.includes('your password')).toBe(password);
      expect(text).toContain('a new setup link from your administrator');
      await dialog.getByRole('button', { name: 'Cancel' }).click();
      await expect(dialog).toHaveCount(0);
    }
  });

  test('a password can confirm instead of a passkey, by keyboard', async ({ page }) => {
    await page.setViewportSize({ width: 390, height: 664 });
    await mockPasskeys(page, { passkey: true, password: true });
    await page.addInitScript(() => {
      navigator.credentials.get = () => Promise.reject(new DOMException('cancelled', 'NotAllowedError'));
    });
    const sent: unknown[] = [];
    await page.route('**/api/v1/passkeys/1/remove/', (r) => {
      sent.push(r.request().postDataJSON());
      return r.fulfill({ json: sent.length === 1 ? refusedAnswer : acceptedAnswer });
    });
    await page.goto(url('passkeys'));
    const remove = page.getByRole('button', { name: 'Remove iPhone' });
    await remove.press('Enter');
    const dialog = page.getByRole('dialog', { name: 'Remove "iPhone"?' });
    await expect(dialog.getByRole('button', { name: 'Cancel' })).toBeFocused();
    await page.keyboard.press('Escape');
    await expect(dialog).toHaveCount(0);
    await expect(remove).toBeFocused();

    await remove.press('Enter');
    await dialog.getByRole('button', { name: 'Confirm and remove' }).press('Enter');
    await expect(dialog.getByRole('status')).toContainText('No passkey was used. You can try again.');
    expect(sent, 'nothing is sent without a confirmation').toHaveLength(0);
    const other = dialog.getByRole('button', { name: 'Use your password instead' });
    await expect(other).toBeEnabled();
    await other.press('Enter');
    const field = dialog.getByLabel('Your password');
    await expect(field).toBeFocused();
    await expectAccessible(page);
    await field.press('Enter');
    expect(sent, 'an empty password is not sent').toHaveLength(0);
    await field.fill('made-up-wrong');
    await field.press('Enter');
    await expect(dialog.getByRole('alert')).toContainText('We could not confirm that it is you. Try again.');
    await expect(field).toHaveValue('');
    await field.fill('made-up-right');
    await field.press('Enter');
    await expect(dialog).toHaveCount(0);
    await expect(page.getByText(/^Removed "iPhone"\./)).toBeVisible();
    expect(sent).toEqual([{ confirmation: { password: 'made-up-wrong' } }, { confirmation: { password: 'made-up-right' } }]);
  });

  test('a refused password does not make the device create a second passkey', async ({ page }) => {
    await mockPasskeys(page, { passkey: false, password: true });
    const cdp = await page.context().newCDPSession(page);
    await cdp.send('WebAuthn.enable');
    const device = await addDevice(cdp);
    await page.route('**/api/v1/passkeys/challenge/', (r) => r.fulfill({ json: {
      challenge: 'AAAA', domain: new URL(url('')).hostname, user: { id: 'AAAA', name: 'x', display_name: 'x' }, exclude: []
    } }));
    const sent: Array<Record<string, unknown>> = [];
    await page.route('**/api/v1/passkeys/', (r) => {
      if (r.request().method() === 'GET') return r.fulfill({ json: { passkeys: [] } });
      sent.push(r.request().postDataJSON());
      return r.fulfill({ json: sent.length === 1 ? refusedAnswer : acceptedAnswer });
    });
    await page.goto(url('passkeys'));
    await page.getByRole('button', { name: 'Add a passkey' }).click();
    const dialog = page.getByRole('dialog', { name: 'Add a passkey' });
    const field = dialog.getByLabel('Your password');
    await expect(field).toBeVisible();
    await expect(dialog.getByRole('button', { name: /passkey instead|Confirm with a passkey/ })).toHaveCount(0);
    await field.fill('made-up-wrong');
    await field.press('Enter');
    await expect(dialog.getByRole('button', { name: 'Create passkey' })).toBeFocused();
    expect(sent, 'adding waits for the passkey').toHaveLength(0);
    await dialog.getByRole('button', { name: 'Create passkey' }).press('Enter');
    await expect(dialog.getByRole('alert')).toContainText('We could not confirm that it is you.');
    await expect(field).toBeFocused();
    await field.fill('made-up-right');
    await field.press('Enter');
    await expect(page.getByText(/^Added "/)).toBeVisible();
    expect((await cdp.send('WebAuthn.getCredentials', { authenticatorId: device })).credentials).toHaveLength(1);
    expect(sent[1].credential_id).toBe(sent[0].credential_id);
    expect(sent[1].confirmation).toEqual({ password: 'made-up-right' });
  });

  test('with no passkey and no password, the person is told how to get a new setup link', async ({ page }) => {
    await mockPasskeys(page, { passkey: false, password: false });
    for (const email of [false, true]) {
      await mockMethods(page, email);
      await page.goto(url('passkeys'));
      await page.getByRole('button', { name: 'Add a passkey' }).click();
      const dialog = page.getByRole('dialog', { name: 'Add a passkey' });
      await expect(dialog.getByRole('status')).toContainText('you need a new setup link');
      await expect(dialog.getByRole('button')).toHaveText(['Cancel']);
      if (email) {
        await dialog.getByRole('link', { name: 'get a new setup link by email' }).click();
        await expect(page.getByLabel('Email address')).toBeVisible();
      } else {
        await expect(dialog).toContainText('Ask your administrator for a new setup link.');
        await expectAccessible(page);
      }
    }
  });

  test('sign-in page: password off, a cancelled prompt, and no answer from the API', async ({ page }) => {
    await page.addInitScript(() => {
      navigator.credentials.get = () => Promise.reject(new DOMException('cancelled', 'NotAllowedError'));
    });
    await page.route('**/jwt-auth/methods', (r) => r.fulfill({ json: { password: false, passkey: true, email: false } }));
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

  // No request in these two tests reaches the API, so no email can be sent.
  test('email on: ask for a link from the sign-in page, by keyboard', async ({ page }) => {
    await page.setViewportSize({ width: 390, height: 664 });
    await mockMethods(page, true);
    const sent: unknown[] = [];
    let answer: 'ok' | 'error' | 'lost' | 'off' = 'ok';
    await page.route('**/jwt-auth/setup/email', (r) => {
      sent.push(r.request().postDataJSON());
      if (answer === 'lost') return r.abort();
      if (answer === 'off') return r.fulfill({ status: 403, json: { error: 'email_off', error_description: 'off' } });
      if (answer === 'error') return r.fulfill({ status: 500, json: { error: 'x', error_description: 'x' } });
      return r.fulfill({ json: { message: 'If an account has this address, a link is on its way to it.' } });
    });
    const field = page.getByLabel('Email address');
    const button = page.getByRole('button', { name: 'Email me a link' });

    await page.goto(url('login'));
    await expect(page.getByText('ask your administrator')).toHaveCount(0);
    await page.getByRole('link', { name: 'Set up or recover your account' }).press('Enter');
    await expect(button).toBeVisible();
    await expectAccessible(page);
    await field.press('Enter');
    expect(sent, 'an empty address is not sent').toHaveLength(0);
    await field.fill('someone@road-kit.test');
    await field.press('Enter');

    await expect(page.getByRole('heading', { name: 'Check your email' })).toBeFocused();
    await expect(page.getByText('If an account has the address someone@road-kit.test, a link is on its way to it.')).toBeVisible();
    await expect(page.getByText('The link lasts 1 hour and works once.')).toBeVisible();
    await expect(page.getByText('spam folder')).toBeVisible();
    await expect(field).toHaveCount(0);
    expect(sent).toEqual([{ email: 'someone@road-kit.test' }]);
    await expectAccessible(page);

    await page.getByRole('button', { name: 'Try again' }).press('Enter');
    await expect(field).toBeFocused();
    for (const failure of ['error', 'lost'] as const) {
      answer = failure;
      await button.click();
      await expect(page.getByRole('alert')).toContainText('The request did not go through.');
      await expect(field).toHaveValue('someone@road-kit.test');
      await expect(button).toBeEnabled();
    }
    answer = 'off';
    await button.click();
    await expect(page.getByRole('status')).toContainText('Ask your administrator for a setup link.');
    await expect(field).toHaveCount(0);
    await page.getByRole('link', { name: 'Back to sign in' }).click();
    await expect(passkeyButton(page)).toBeVisible();
  });

  test('the email page is offered for a refused link only when email is on', async ({ page }) => {
    await page.route('**/jwt-auth/setup/challenge', (r) =>
      r.fulfill({ status: 401, json: { error: 'invalid_link', error_description: 'x' } }));
    await mockMethods(page, false);
    await page.goto(url('setup/email'));
    await expect(page.getByText('Ask your administrator for a setup link.')).toBeVisible();
    await expect(page.getByLabel('Email address')).toHaveCount(0);
    await page.goto(url('setup#made-up'));
    await expect(page.getByRole('alert')).toContainText('Ask your administrator for a new one.');
    await expect(page.getByRole('link', { name: 'Get a new link by email' })).toHaveCount(0);

    await mockMethods(page, true);
    await page.goto('about:blank');
    await page.goto(url('setup#made-up'));
    await expect(page.getByRole('alert')).toContainText('expired or has already been used');
    await page.getByRole('link', { name: 'Get a new link by email' }).click();
    await expect(page.getByLabel('Email address')).toBeVisible();
  });
});
