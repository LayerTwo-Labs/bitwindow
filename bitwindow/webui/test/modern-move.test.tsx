import { cleanup, fireEvent, render, screen } from '@testing-library/react';
import { afterEach, describe, expect, it, vi } from 'vitest';
import { MoveEnd, MoveEnds, SpeedCard } from '@/components/modern/move';

afterEach(cleanup);

describe('MoveEnd', () => {
  it('opens its menu', () => {
    const pick = vi.fn();
    render(<MoveEnd icon="zap" title="Thunder" subtitle="0.5 ECX" menu={[{ label: 'BitNames', onSelect: pick }]} />);
    fireEvent.click(screen.getByRole('button', { name: /Thunder/ }));
    fireEvent.click(screen.getByRole('menuitem', { name: 'BitNames' }));
    expect(pick).toHaveBeenCalled();
  });

  it('has no tap with no menu', () => {
    render(<MoveEnd icon="layers" title="eCash" subtitle="1 ECX" menu={null} />);
    expect((screen.getByRole('button', { name: /eCash/ }) as HTMLButtonElement).disabled).toBe(true);
  });
});

describe('MoveEnds', () => {
  it('turns the direction', () => {
    const turn = vi.fn();
    render(<MoveEnds first={<div>A</div>} second={<div>B</div>} onTurn={turn} />);
    fireEvent.click(screen.getByRole('button', { name: 'Change Direction' }));
    expect(turn).toHaveBeenCalled();
  });
});

describe('SpeedCard', () => {
  it('shows the selected card and dims a card with no tap', () => {
    render(
      <>
        <SpeedCard title="Fast" time="In minutes" detail="Not for Thunder" selected={false} onClick={null} />
        <SpeedCard title="Slow" time="In 6 to 12 weeks" detail="Fee 0.0001 ECX" selected onClick={() => {}} />
      </>,
    );
    expect((screen.getByRole('button', { name: /Fast/ }) as HTMLButtonElement).disabled).toBe(true);
    expect(screen.getByRole('button', { name: /Slow/ }).getAttribute('aria-pressed')).toBe('true');
  });
});
