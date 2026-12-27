import { cn } from 'cn';
import type { ComponentProps } from 'react';
import { Link } from 'react-router-dom';

import { buttonVariants } from '../ui/button';
import { control } from './styles';

// A link that looks like a button, for going to another page to do something there.
export function ButtonLink({ variant, className, ...props }: ComponentProps<typeof Link> & {
  variant?: 'default' | 'outline';
}) {
  return (
    <Link
      className={cn(buttonVariants({ variant }), control, 'px-4 no-underline', variant === 'outline' && 'text-foreground', className)}
      {...props}
    />
  );
}
