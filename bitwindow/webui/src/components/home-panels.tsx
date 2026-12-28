'use client';

import { createContext, type ReactNode, useContext, useState } from 'react';
import { ManageTopicsDialog } from '@/components/news-topics';

type Render = (close: () => void) => ReactNode;

/** Opens a panel in the right column of the page, or the topics dialog. */
export type HomePanels = { show: (render: Render) => void; manageTopics: () => void };

const PanelsContext = createContext<HomePanels | null>(null);

export const HomePanelsProvider = PanelsContext.Provider;

export function useHomePanels(): HomePanels {
  const panels = useContext(PanelsContext);
  if (!panels) {
    throw new Error('useHomePanels needs a HomePanelsProvider');
  }
  return panels;
}

/** The open panel of a page and the functions that open one. */
export function useHomePanelState() {
  const [render, setRender] = useState<{ draw: Render } | null>(null);
  const [topics, setTopics] = useState(false);
  const close = () => setRender(null);
  const panels: HomePanels = {
    show: (draw) => setRender({ draw }),
    manageTopics: () => setTopics(true),
  };
  return {
    panels,
    panel: render ? render.draw(close) : null,
    close,
    dialog: topics ? <ManageTopicsDialog onClose={() => setTopics(false)} /> : null,
  };
}
