import { Check } from 'lucide-react';

// The circle that completes or reopens a todo. It fills as soon as it is pressed, and empties again
// if the database refuses.
export function TodoTick({ title, checked, onPress }: { title: string; checked: boolean; onPress: () => void }) {
  return (
    <button
      aria-checked={checked}
      aria-label={`Done: ${title}`}
      className="group/tick -ml-2.5 flex size-11 shrink-0 items-center justify-center rounded-full outline-none focus-visible:ring-3 focus-visible:ring-ring/50 sm:size-10"
      onClick={onPress}
      role="checkbox"
      type="button"
    >
      <span
        aria-hidden="true"
        className="flex size-[22px] items-center justify-center rounded-full border-2 border-ink-muted text-primary-foreground transition-colors duration-200 group-hover/tick:border-primary group-aria-checked/tick:border-primary group-aria-checked/tick:bg-primary motion-reduce:transition-none"
      >
        <Check
          className="size-3.5 scale-50 opacity-0 transition duration-200 group-aria-checked/tick:scale-100 group-aria-checked/tick:opacity-100 motion-reduce:transition-none"
          strokeWidth={3}
        />
      </span>
    </button>
  );
}
