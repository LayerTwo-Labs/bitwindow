'use client';

import { createContext, type ReactNode, useContext, useState } from 'react';
import { TopicsPanel } from '@/components/news-topics';

type Render = (close: () => void) => ReactNode;

/** Opens a panel in the right column of the page, or the topics panel. A phone shows a phonePage panel over the whole screen. */
export type HomePanels = { show: (render: Render, phonePage?: boolean) => void; manageTopics: () => void };

const PanelsContext = createContext<HomePanels | null>(null);

export const HomePanelsProvider = PanelsContext.Provider;

export function useHomePanels(): HomePanels {
  const panels = useContext(PanelsContext);
  if (!panels) {
    throw new Error('useHomePanels needs a HomePanelsProvider');
  }
  return panels;
}

/** Draws the topics panel. */
export const topicsPanel: Render = (close) => <TopicsPanel onClose={close} />;

/** The open panel of a page and the functions that open one. */
export function useHomePanelState() {
  const [render, setRender] = useState<{ draw: Render; phonePage: boolean } | null>(null);
  const close = () => setRender(null);
  const show = (draw: Render, phonePage = false) => setRender({ draw, phonePage });
  const panels: HomePanels = { show, manageTopics: () => show(topicsPanel) };
  return { panels, panel: render ? render.draw(close) : null, phonePage: render?.phonePage ?? false, close };
}
