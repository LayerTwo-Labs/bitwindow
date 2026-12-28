import { cleanup, fireEvent, render, screen } from '@testing-library/react';
import { afterEach, describe, expect, it, vi } from 'vitest';
import { Button } from '@/components/modern/parts';
import { Step } from '@/components/modern/step';

afterEach(cleanup);

describe('Step', () => {
  it('shows the title, the text, the error over the buttons and a back button', () => {
    const onBack = vi.fn();
    render(
      <Step title="Unlock Your Wallet" text="Type the password." onBack={onBack} error="Wrong password" buttons={<Button label="Unlock" onClick={vi.fn()} />}>
        <p>field</p>
      </Step>,
    );
    const step = screen.getByRole('region', { name: 'Unlock Your Wallet' });
    expect(screen.getByRole('heading', { name: 'Unlock Your Wallet' })).toBeTruthy();
    expect(step.textContent).toContain('Type the password.');
    expect(screen.getByRole('alert').textContent).toBe('Wrong password');
    fireEvent.click(screen.getByRole('button', { name: 'Back' }));
    expect(onBack).toHaveBeenCalledOnce();
  });

  it('takes no input and dims the back button while busy', () => {
    render(
      <Step title="Create" onBack={vi.fn()} busy>
        <button type="button">inside</button>
      </Step>,
    );
    expect((screen.getByRole('button', { name: 'Back' }) as HTMLButtonElement).disabled).toBe(true);
    expect(screen.getByText('inside').closest('[inert]')).not.toBeNull();
  });

  it('shows a panel beside the card and a done mark', () => {
    render(<Step title="Created" done panel={<section aria-label="Ask">ask</section>} />);
    expect(screen.getByRole('complementary', { name: 'Panel' }).textContent).toBe('ask');
    expect(screen.queryByRole('button', { name: 'Back' })).toBeNull();
  });
});
