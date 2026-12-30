'use client';

import { createContext, useContext } from 'react';

/** Opens the phone chain picker. Null outside the phone shell. */
export const ChainPickerContext = createContext<(() => void) | null>(null);

export function useOpenChainPicker(): (() => void) | null {
  return useContext(ChainPickerContext);
}
