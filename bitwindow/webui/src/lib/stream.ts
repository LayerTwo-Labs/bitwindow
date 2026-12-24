'use client';

import { Code, ConnectError } from '@connectrpc/connect';
import { useEffect, useRef, useState } from 'react';

/**
 * Reads a server stream while the component lives. It opens the stream again
 * after an error or an end, with a growing wait.
 */
export function useStream<T>(open: (signal: AbortSignal) => AsyncIterable<T>, onMessage: (message: T) => void) {
  const [error, setError] = useState<string | null>(null);
  const openRef = useRef(open);
  const onMessageRef = useRef(onMessage);
  useEffect(() => {
    openRef.current = open;
    onMessageRef.current = onMessage;
  });

  useEffect(() => {
    const abort = new AbortController();
    let wait = 500;
    (async () => {
      while (!abort.signal.aborted) {
        try {
          for await (const message of openRef.current(abort.signal)) {
            wait = 500;
            setError(null);
            onMessageRef.current(message);
          }
        } catch (err) {
          if (abort.signal.aborted) {
            return;
          }
          const connectErr = ConnectError.from(err);
          if (connectErr.code === Code.Unauthenticated) {
            return;
          }
          setError(connectErr.rawMessage);
        }
        await new Promise((resolve) => setTimeout(resolve, wait));
        wait = Math.min(wait * 2, 10_000);
      }
    })();
    return () => abort.abort();
  }, []);

  return error;
}
