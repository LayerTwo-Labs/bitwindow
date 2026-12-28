import { cleanup, render, screen } from '@testing-library/react';
import { afterEach, describe, expect, it } from 'vitest';
import { PanelLayer, StepLayer } from '@/components/modern/layer';
import { Panel } from '@/components/modern/page';
import { Step } from '@/components/modern/step';

afterEach(cleanup);

describe('layers', () => {
  it('shows a step over the whole window', () => {
    const { container } = render(
      <StepLayer>
        <Step title="Import Descriptor" />
      </StepLayer>,
    );
    expect(screen.getByRole('region', { name: 'Import Descriptor' })).toBeTruthy();
    expect((container.firstChild as HTMLElement).className).toContain('fixed inset-0');
  });

  it('shows a panel at the right, over a scrim', () => {
    render(
      <PanelLayer>
        <Panel title="Encrypt Wallet" onClose={null} />
      </PanelLayer>,
    );
    const aside = screen.getByRole('complementary', { name: 'Panel' });
    expect(aside.className).toContain('fixed');
    expect(screen.getByRole('region', { name: 'Encrypt Wallet' })).toBeTruthy();
  });
});
