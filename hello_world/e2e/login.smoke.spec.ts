import { expect, test } from '@playwright/test';

function requiredEnv(name: string): string {
  const value = process.env[name];

  if (!value) {
    throw new Error(`Missing required environment variable: ${name}`);
  }

  return value;
}

function buildUrl(baseUrl: string, relativePath: string): string {
  return new URL(relativePath, baseUrl.endsWith('/') ? baseUrl : `${baseUrl}/`).toString();
}

test('protected route redirects to login when no token is present', async ({ page }) => {
  const appUrl = requiredEnv('ROAD_APP_URL');

  await page.goto(buildUrl(appUrl, 'session'));
  await expect(page).toHaveURL(/\/login$/);
  await expect(page.getByRole('heading', { name: 'Sign in' })).toBeVisible();
});

test('browser login reaches the protected session page', async ({ page }) => {
  const appUrl = requiredEnv('ROAD_APP_URL');
  // TEST_ENDPOINT_ADMIN and the password bin/run-browser-smoke.sh generated for this run.
  const username = requiredEnv('TEST_LOGIN_USERNAME');
  const password = requiredEnv('TEST_LOGIN_PASSWORD');

  await page.goto(buildUrl(appUrl, 'login'));
  await page.getByLabel('User name').fill(username);
  await page.getByLabel('Password').fill(password);
  await page.getByRole('button', { name: 'Sign in', exact: true }).click();

  // After sign-in the person lands on Home (spec-patch-18 7.1), and finds the session facts in the
  // account menu, in the session drawer. A person with no todos sees the welcome instead of the greeting.
  await expect(page).toHaveURL(/\/ui\/[^/]+\/?$/);
  await expect(page.getByRole('heading', { level: 1 })).toContainText(/Good (morning|afternoon|evening)|Welcome to/);
  await page.getByRole('button', { name: /Account menu/ }).click();
  await page.getByRole('menuitem', { name: 'Session details' }).click();
  const drawer = page.getByRole('dialog', { name: 'Session details' });
  await expect(drawer.locator('dt', { hasText: 'Principal' }).locator('xpath=following-sibling::dd')).toContainText(username);
  await expect(drawer.locator('dt', { hasText: 'Current user' }).locator('xpath=following-sibling::dd')).toContainText(username);

  const token = await page.evaluate(() => window.sessionStorage.getItem('auth_token'));
  expect(token).toBeTruthy();
});
