import { cleanup, fireEvent, render, screen, waitFor } from '@testing-library/react';
import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest';
import { PasskeyLanding, SessionFailed } from '@/components/passkey-landing';

const session = vi.hoisted(() => ({
  usedPasskeyBefore: false,
  start: vi.fn(async () => {}),
  prepareAccount: vi.fn(),
  getStarted: vi.fn(async () => {}),
  signInWithExistingPasskey: vi.fn(async () => 'noPasskeyFound'),
  signInFromOtherDevice: vi.fn(async () => {}),
  createPasskey: vi.fn(async () => {}),
}));

vi.mock('@/lib/rpc', async (original) => ({
  ...(await original<typeof import('@/lib/rpc')>()),
  usePublicSession: () => session,
}));

const labels = () => screen.getAllByRole('button').map((b) => b.textContent);
const click = (name: string) => fireEvent.click(screen.getByRole('button', { name }));

describe('PasskeyLanding', () => {
  beforeEach(() => {
    vi.clearAllMocks();
    session.usedPasskeyBefore = false;
  });
  afterEach(cleanup);

  it('starts a new user with no sign-in', async () => {
    render(<PasskeyLanding />);
    expect(labels()).toEqual(['Get Started', 'Sign In']);
    click('Get Started');
    await waitFor(() => expect(session.getStarted).toHaveBeenCalledOnce());
    expect(session.signInWithExistingPasskey).not.toHaveBeenCalled();
  });

  it('puts Sign In first in a browser that used a passkey before', () => {
    session.usedPasskeyBefore = true;
    render(<PasskeyLanding />);
    expect(labels()).toEqual(['Sign In', 'Get Started']);
  });

  it('offers a new passkey, a new try and another device after a sign-in with no passkey', async () => {
    render(<PasskeyLanding />);
    click('Sign In');
    await screen.findByRole('heading', { name: 'No Passkey Used' });
    await waitFor(() => expect(screen.getByRole<HTMLButtonElement>('button', { name: 'Try Again' }).disabled).toBe(false));
    expect(labels()).toEqual(['Create a Passkey', 'Try Again', 'Use a Passkey from Another Device']);
    click('Use a Passkey from Another Device');
    await waitFor(() => expect(session.signInFromOtherDevice).toHaveBeenCalledOnce());
    await waitFor(() => expect(screen.getByRole<HTMLButtonElement>('button', { name: 'Create a Passkey' }).disabled).toBe(false));
    click('Create a Passkey');
    await waitFor(() => expect(session.createPasskey).toHaveBeenCalledOnce());
  });

  it('shows the error of a failed start', async () => {
    session.getStarted.mockRejectedValueOnce(new Error('the server is down'));
    render(<PasskeyLanding />);
    click('Get Started');
    expect(await screen.findByText(/the server is down/i)).toBeTruthy();
  });
});

describe('SessionFailed', () => {
  afterEach(cleanup);

  it('offers a new try and a sign-in, and no new account', async () => {
    vi.clearAllMocks();
    render(<SessionFailed error="The server got too many requests." />);
    expect(screen.getByText('The server got too many requests.')).toBeTruthy();
    expect(labels()).toEqual(['Try Again', 'Sign In']);
    click('Try Again');
    await waitFor(() => expect(session.start).toHaveBeenCalledOnce());
    await waitFor(() => expect(screen.getByRole<HTMLButtonElement>('button', { name: 'Sign In' }).disabled).toBe(false));
    click('Sign In');
    await waitFor(() => expect(session.signInWithExistingPasskey).toHaveBeenCalledOnce());
  });
});
