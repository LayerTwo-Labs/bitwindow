'use client';

import { useEffect, useRef } from 'react';

let depth = 0;

/** The count of in-app history entries before the current page. */
export function historyDepth(): number {
  return depth;
}

/** Follows the in-app moves to path, so that historyDepth knows if a back stays in the app. */
export function useTrackHistory(path: string) {
  const entries = useRef([path]);
  const position = useRef(0);
  const popped = useRef(false);
  useEffect(() => {
    const onPop = () => {
      popped.current = true;
    };
    window.addEventListener('popstate', onPop);
    return () => window.removeEventListener('popstate', onPop);
  }, []);
  useEffect(() => {
    const i = position.current;
    if (path === entries.current[i]) {
      depth = i;
      return;
    }
    const pop = popped.current;
    popped.current = false;
    if (pop && entries.current[i - 1] === path) {
      position.current = i - 1;
    } else if (pop && entries.current[i + 1] === path) {
      position.current = i + 1;
    } else {
      entries.current = [...entries.current.slice(0, i + 1), path];
      position.current = i + 1;
    }
    depth = position.current;
  }, [path]);
}
