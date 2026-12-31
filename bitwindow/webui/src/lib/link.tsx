import { type AnchorHTMLAttributes, type MouseEvent, useEffect } from 'react';
import { appRouter } from '@/lib/router';

type LinkProps = AnchorHTMLAttributes<HTMLAnchorElement> & { href: string; replace?: boolean; scroll?: boolean };

const plainClick = (e: MouseEvent<HTMLAnchorElement>) =>
  e.button === 0 && !e.metaKey && !e.ctrlKey && !e.shiftKey && !e.altKey && !e.currentTarget.target;

/** An anchor to a page of the app. A plain click moves with the router, with no page load. */
export default function Link({ href, replace, scroll, onClick, ...rest }: LinkProps) {
  useEffect(() => appRouter.prefetch(href), [href]);
  return (
    <a
      {...rest}
      href={href}
      onClick={(e) => {
        onClick?.(e);
        if (!e.defaultPrevented && plainClick(e)) {
          e.preventDefault();
          appRouter.navigate(href, { replace, scroll });
        }
      }}
    />
  );
}
