'use client';

import { Code, ConnectError } from '@connectrpc/connect';
import { useEffect, useRef, useState } from 'react';

type Open<T> = (signal: AbortSignal) => AsyncIterable<T>;

/** Reads the stream until the signal aborts. It opens the stream again after an error or an end, with a growing wait. */
async function readStream<T>(
  open: () => Open<T>,
  onMessage: (message: T) => void,
  onError: (error: string | null) => void,
  signal: AbortSignal,
) {
  let wait = 500;
  while (!signal.aborted) {
    try {
      for await (const message of open()(signal)) {
        wait = 500;
        onError(null);
        onMessage(message);
      }
    } catch (err) {
      if (signal.aborted) {
        return;
      }
      const connectErr = ConnectError.from(err);
      if (connectErr.code === Code.Unauthenticated) {
        return;
      }
      onError(connectErr.rawMessage);
    }
    await new Promise((resolve) => setTimeout(resolve, wait));
    wait = Math.min(wait * 2, 10_000);
  }
}

/**
 * Reads a server stream while the component lives. It opens the stream again
 * after an error or an end, with a growing wait.
 */
export function useStream<T>(open: Open<T>, onMessage: (message: T) => void) {
  const [error, setError] = useState<string | null>(null);
  const openRef = useRef(open);
  const onMessageRef = useRef(onMessage);
  useEffect(() => {
    openRef.current = open;
    onMessageRef.current = onMessage;
  });

  useEffect(() => {
    const abort = new AbortController();
    void readStream(
      () => openRef.current,
      (message) => onMessageRef.current(message),
      setError,
      abort.signal,
    );
    return () => abort.abort();
  }, []);

  return error;
}

type Listener = { onMessage: (message: unknown) => void; onError: (error: string | null) => void };
type Shared = { listeners: Set<Listener>; open: Open<unknown>; abort: AbortController };

const shared = new Map<string, Shared>();

/**
 * useStream for a stream that all components with the same key read through one connection.
 * The browser holds only six connections to one host, so each stream must open one time only.
 */
export function useSharedStream<T>(key: string, open: Open<T>, onMessage: (message: T) => void) {
  const [error, setError] = useState<string | null>(null);
  const openRef = useRef(open);
  const onMessageRef = useRef(onMessage);
  useEffect(() => {
    openRef.current = open;
    onMessageRef.current = onMessage;
  });

  useEffect(() => {
    const listener: Listener = { onMessage: (message) => onMessageRef.current(message as T), onError: setError };
    let stream = shared.get(key);
    if (!stream) {
      const created: Shared = { listeners: new Set(), open: openRef.current as Open<unknown>, abort: new AbortController() };
      shared.set(key, created);
      void readStream(
        () => created.open,
        (message) => {
          for (const l of created.listeners) {
            l.onMessage(message);
          }
        },
        (err) => {
          for (const l of created.listeners) {
            l.onError(err);
          }
        },
        created.abort.signal,
      );
      stream = created;
    }
    stream.listeners.add(listener);
    const own = stream;
    return () => {
      own.listeners.delete(listener);
      if (own.listeners.size === 0) {
        own.abort.abort();
        shared.delete(key);
      }
    };
  }, [key]);

  return error;
}
