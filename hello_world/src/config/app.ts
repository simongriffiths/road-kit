// This app's identity (ADR 02, spec-patch-18 section 5). Owned by the app: a fork edits this file
// and src/brand.css, and nothing else, to look like its own product.

import type { AppIconName } from '../components/road/icons';

export interface NavItem {
  to: string;
  label: string;
  icon: AppIconName;
}

export const app = {
  name: 'Shared Todos',
  description: 'One todo list for you and your agents.',
  // 'topbar' suits up to about six sections; 'sidebar' suits more.
  layout: 'topbar' as 'topbar' | 'sidebar',
  nav: [
    { to: '/', label: 'Home', icon: 'home' },
    { to: '/todos', label: 'Todos', icon: 'list' },
    { to: '/agents', label: 'Agents', icon: 'bot' },
    { to: '/activity', label: 'Activity', icon: 'activity' }
  ] as NavItem[],
  points: [
    'Add todos, set due dates and see what is due today.',
    'Let agents such as Claude Code work on the same list.',
    'See what you and your agents have done.'
  ]
};

export function pageTitle(page?: string): string {
  return page ? `${page} · ${app.name}` : app.name;
}
