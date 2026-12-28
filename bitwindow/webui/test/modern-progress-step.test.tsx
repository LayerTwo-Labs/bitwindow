import { cleanup, render, screen } from '@testing-library/react';
import { afterEach, describe, expect, it } from 'vitest';
import { ProgressStep, stepTime } from '@/components/modern/progress-step';

afterEach(cleanup);

describe('stepTime', () => {
  it('gives milliseconds, seconds with three decimals, or minutes', () => {
    expect(stepTime(850)).toBe('850ms');
    expect(stepTime(4200)).toBe('4.200s');
    expect(stepTime(65_000)).toBe('1m05s');
  });
});

describe('ProgressStep', () => {
  it('shows a spinner while the step runs and no time', () => {
    render(<ProgressStep name="Validating Backup File" active done={false} ms={null} />);
    expect(screen.getByRole('status', { name: 'Loading' })).toBeTruthy();
    expect(screen.getByText('Validating Backup File')).toBeTruthy();
  });

  it('shows the time of a step that ended, and a red name for a failed step', () => {
    const { container } = render(<ProgressStep name="Restore Complete" active={false} done={false} failed ms={1500} />);
    expect(screen.getByText('1.500s')).toBeTruthy();
    expect(screen.getByText('Restore Complete').className).toContain('text-negative');
    expect(container.querySelector('[role="status"]')).toBeNull();
  });
});
