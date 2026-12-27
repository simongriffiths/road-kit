import { expect, test } from '@playwright/test';

// Todos in a real browser (spec-patch-17 section 5), run by bin/run-agent-tests.sh with a short-lived
// token for TEST_AGENT_OWNER. Titles start "agent-test"; test/agents/90_cleanup.sql removes all of
// that person's todos. Skipped when its environment is absent, so bin/run-browser-smoke.sh still runs on its own.

const env = (n: string) => process.env[n] ?? '';
const ready = Boolean(env('ROAD_APP_URL') && env('TOKEN_OWNER') && env('ORDS_BASE_URL'));

const api = (path: string, init: RequestInit = {}) =>
  fetch(`${env('ORDS_BASE_URL')}${path}`, {
    ...init,
    headers: { Authorization: `Bearer ${env('TOKEN_OWNER')}`, 'Content-Type': 'application/json', 'Accept-Version': '0' }
  }).then((r) => r.json() as Promise<Record<string, any>>);

test.describe('Todos', () => {
  test.skip(!ready, 'agent test environment not set');

  test('add, refuse a repeat, edit, meet a stale token, complete, undo, search, reopen, delete, keyboard, 320 pixels', async ({ page }) => {
    const badRequests: string[] = [];
    page.on('response', (r) => { if (r.status() === 400) badRequests.push(`${r.request().method()} ${r.url()}`); });

    await page.addInitScript((t) => window.sessionStorage.setItem('auth_token', t), env('TOKEN_OWNER'));
    await page.goto(new URL('todos', env('ROAD_APP_URL').replace(/\/?$/, '/')).toString());

    const stamp = Date.now();
    const title = `agent-test todo ${stamp}`;
    const newTodo = page.getByLabel('New todo');
    const add = async (t: string) => {
      await newTodo.fill(t);
      await page.getByRole('button', { name: 'Add', exact: true }).click();
    };
    const row = (t: string) => page.locator('[data-testid^="todo-"]', { hasText: t });
    const tick = (t: string) => row(t).getByRole('checkbox', { name: `Done: ${t}`, exact: true });
    const choose = async (t: string, item: 'Edit' | 'Delete') => {
      await row(t).getByRole('button', { name: /^Edit or delete/ }).click();
      await page.getByRole('menuitem', { name: item }).click();
    };
    const editTitle = page.getByLabel('Title', { exact: true });
    const tab = (name: 'Open' | 'Done') => page.getByRole('group', { name: 'Show' }).getByRole('button', { name, exact: true });

    // 1. Add, and see it in Open.
    await add(title);
    await expect(row(title)).toHaveCount(1);
    await expect(newTodo).toHaveValue('');

    // 2. The same title again is refused with the database's words, beside the form; one copy remains.
    await add(title);
    await expect(page.getByRole('region', { name: 'Add a todo' }).getByRole('status')).toContainText(/already|title/i);
    await expect(newTodo).toHaveValue(title);
    await expect(row(title)).toHaveCount(1);

    // 3. Edit the title.
    const revised = `${title} revised`;
    await choose(title, 'Edit');
    await expect(editTitle).toBeFocused();
    await editTitle.fill(revised);
    await page.getByRole('button', { name: 'Save' }).click();
    await expect(row(revised)).toHaveCount(1);
    await expect(page.getByRole('status')).toHaveCount(0);

    // 4. Someone else changes it while the form is open: stale-token notice in the row, text
    // kept, second save accepted. The other person's notes are kept too.
    const found = await api(`/todos/?status=OPEN&query=${stamp}`);
    const id = found.items[0].todo_id as number;
    await choose(revised, 'Edit');
    const mine = `${title} mine`;
    await editTitle.fill(mine);
    const fresh = await api(`/todos/${id}/`);
    const other = await api(`/todos/${id}/revisions/`, {
      method: 'POST',
      body: JSON.stringify({ read_token: fresh.read_token, notes: 'changed elsewhere' })
    });
    expect(other.decision).toBe('accepted');
    await page.getByRole('button', { name: 'Save' }).click();
    await expect(page.getByTestId(`todo-${id}`).getByRole('status')).toContainText('Someone changed this todo while you were looking');
    await expect(editTitle).toHaveValue(mine);
    await page.getByRole('button', { name: 'Save' }).click();
    await expect(row(mine)).toHaveCount(1);
    await expect(row(mine)).toContainText('changed elsewhere');
    await expect(page.getByRole('status')).toHaveCount(0);

    // 5. Tick it, take that back with Undo, tick it again, find it in Done, reopen.
    await tick(mine).click();
    await expect(row(mine)).toHaveCount(0);
    await page.getByRole('button', { name: 'Undo' }).click();
    await expect(row(mine)).toHaveCount(1);
    await expect(page.getByRole('status')).toHaveCount(0);
    await tick(mine).click();
    await expect(row(mine)).toHaveCount(0);
    await tab('Done').click();
    await expect(tick(mine)).toHaveAttribute('aria-checked', 'true');
    await tick(mine).click();
    await expect(row(mine)).toHaveCount(0);
    await tab('Open').click();
    await expect(row(mine)).toHaveCount(1);

    // 6. The list filters as the person types, and the box keeps the focus.
    const search = page.getByLabel('Search titles');
    await search.pressSequentially('no title has this');
    await expect(row(mine)).toHaveCount(0);
    await expect(search).toBeFocused();
    await search.fill(String(stamp));
    await expect(row(mine)).toHaveCount(1);
    await search.fill('');

    // 7. Delete asks first. Cancel keeps the todo and returns the focus. Delete removes it from both tabs.
    const dialog = page.getByRole('dialog', { name: `Delete "${mine}"?` });
    await choose(mine, 'Delete');
    await expect(dialog.getByRole('button', { name: 'Cancel' })).toBeFocused();
    await page.keyboard.press('Escape');
    await expect(dialog).toHaveCount(0);
    await expect(row(mine).getByRole('button', { name: /^Edit or delete/ })).toBeFocused();
    await choose(mine, 'Delete');
    await dialog.getByRole('button', { name: 'Delete' }).click();
    await expect(row(mine)).toHaveCount(0);
    await tab('Done').click();
    await expect(row(mine)).toHaveCount(0);
    await tab('Open').click();

    // 8. Add using only the keyboard.
    const keyed = `agent-test keyboard ${stamp}`;
    await newTodo.focus();
    await page.keyboard.type(keyed);
    await page.keyboard.press('Tab');
    await expect(page.getByRole('button', { name: 'Add', exact: true })).toBeFocused();
    await page.keyboard.press('Enter');
    await expect(row(keyed)).toHaveCount(1);

    // 9. At 320 pixels the page does not scroll sideways.
    await page.setViewportSize({ width: 320, height: 700 });
    const wide = await page.evaluate(() => document.documentElement.scrollWidth > document.documentElement.clientWidth);
    expect(wide).toBe(false);

    expect(badRequests, 'the page made a wrong call').toEqual([]);
  });
});
