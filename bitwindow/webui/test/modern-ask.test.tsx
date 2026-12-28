import { cleanup, fireEvent, render, screen, waitFor } from '@testing-library/react';
import { afterEach, describe, expect, it, vi } from 'vitest';
import { ConfirmPanel } from '@/components/modern/ask';

afterEach(cleanup);

describe('ConfirmPanel', () => {
  it('runs the action, shows its error, and closes after a good try', async () => {
    const onClose = vi.fn();
    const onConfirm = vi.fn().mockRejectedValueOnce(new Error('node is down')).mockResolvedValueOnce(undefined);
    render(
      <ConfirmPanel title="Switch?" text="It restarts." action="Switch" onConfirm={onConfirm} onClose={onClose}>
        <p>Nothing is deleted.</p>
      </ConfirmPanel>,
    );
    const panel = screen.getByRole('region', { name: 'Switch?' });
    expect(panel.textContent).toContain('It restarts.');
    expect(panel.textContent).toContain('Nothing is deleted.');
    fireEvent.click(screen.getByRole('button', { name: 'Switch' }));
    expect(await screen.findByText('Node is down')).toBeTruthy();
    expect(onClose).not.toHaveBeenCalled();
    fireEvent.click(screen.getByRole('button', { name: 'Switch' }));
    await waitFor(() => expect(onClose).toHaveBeenCalledTimes(1));
    expect(onConfirm).toHaveBeenCalledTimes(2);
  });

  it('calls onDone in place of onClose after the action', async () => {
    const onClose = vi.fn();
    const onDone = vi.fn();
    render(<ConfirmPanel title="Clear?" action="Clear" onConfirm={async () => {}} onClose={onClose} onDone={onDone} />);
    fireEvent.click(screen.getByRole('button', { name: 'Clear' }));
    await waitFor(() => expect(onDone).toHaveBeenCalledTimes(1));
    expect(onClose).not.toHaveBeenCalled();
  });

  it('dims the button while it is not enabled', () => {
    render(<ConfirmPanel title="Reset?" action="Reset" enabled={false} onConfirm={async () => {}} onClose={() => {}} />);
    expect((screen.getByRole('button', { name: 'Reset' }) as HTMLButtonElement).disabled).toBe(true);
  });
});
