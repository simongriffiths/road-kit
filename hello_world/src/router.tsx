import { Navigate, createBrowserRouter } from 'react-router-dom';

import { AppShell } from './components/road/AppShell';
import { RequireAuth } from './components/RequireAuth';
import { ROUTER_BASENAME } from './config/runtime';
import { ActivityPage } from './pages/ActivityPage';
import { AgentsPage } from './pages/AgentsPage';
import { HomePage } from './pages/HomePage';
import { LoginPage } from './pages/LoginPage';
import { PasskeysPage } from './pages/PasskeysPage';
import { SessionPage } from './pages/SessionPage';
import { SetupEmailPage } from './pages/SetupEmailPage';
import { SetupPage } from './pages/SetupPage';
import { TodosPage } from './pages/TodosPage';

// Sign in and the passkey setup pages sit outside the shell. Every other screen needs a token and renders inside AppShell
// (spec-patch-18 section 8).
export const router = createBrowserRouter(
  [
    { path: '/index.html', element: <Navigate replace to="/" /> },
    { path: '/login', element: <LoginPage /> },
    { path: '/setup', element: <SetupPage /> },
    { path: '/setup/email', element: <SetupEmailPage /> },
    {
      element: <RequireAuth />,
      children: [
        {
          element: <AppShell />,
          children: [
            { path: '/', element: <HomePage /> },
            { path: '/session', element: <SessionPage /> },
            { path: '/activity', element: <ActivityPage /> },
            { path: '/agents', element: <AgentsPage /> },
            { path: '/passkeys', element: <PasskeysPage /> },
            { path: '/todos', element: <TodosPage /> }
          ]
        }
      ]
    }
  ],
  { basename: ROUTER_BASENAME }
);
