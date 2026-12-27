import type { ReactNode } from 'react';

// The heading of Home, on the same main colour as the sign-in page. In the dark theme that colour is
// light, and a panel this size would be brighter than everything around it, so the dark theme uses
// the soft tint of the main colour.
export function BrandPanel({ eyebrow, title, description, action, children }: {
  eyebrow?: string;
  title: string;
  description?: ReactNode;
  action?: ReactNode;
  children?: ReactNode;
}) {
  return (
    <section className="flex flex-col gap-6 rounded-xl bg-primary-strong p-5 text-primary-foreground shadow-(--shadow-panel) sm:p-8 dark:bg-primary-soft dark:text-foreground">
      <div className="flex flex-wrap items-end gap-x-6 gap-y-4">
        <div className="min-w-0 flex-1 basis-64">
          {eyebrow ? <p className="m-0 mb-1 text-sm">{eyebrow}</p> : null}
          <h1 className="m-0 text-balance text-3xl font-semibold tracking-tight sm:text-4xl">{title}</h1>
          {description ? <p className="m-0 mt-2 text-[15px]">{description}</p> : null}
        </div>
        {action}
      </div>
      {children}
    </section>
  );
}

// For a button or link on the panel. The usual button and its focus ring are the panel's own colour.
export const onBrandPanel =
  'bg-primary-foreground text-primary-strong hover:bg-primary-foreground/90 focus-visible:border-primary-strong focus-visible:ring-primary-foreground '
  + 'dark:bg-primary dark:text-primary-foreground dark:hover:bg-primary/90 dark:focus-visible:ring-foreground';
