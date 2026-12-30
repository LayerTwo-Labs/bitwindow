let iosSwitch: HTMLLabelElement | null = null;

// iOS Safari has no navigator.vibrate; a tap on a switch input plays the system haptic (iOS 18+).
function switchLabel(): HTMLLabelElement {
  if (iosSwitch?.isConnected) {
    return iosSwitch;
  }
  const label = document.createElement('label');
  label.setAttribute('aria-hidden', 'true');
  label.style.display = 'none';
  const input = document.createElement('input');
  input.type = 'checkbox';
  input.setAttribute('switch', '');
  input.tabIndex = -1;
  label.append(input);
  document.body.append(label);
  iosSwitch = label;
  return label;
}

/** A short haptic tap. Call it in the user gesture. */
export function haptic(): void {
  if (typeof navigator.vibrate === 'function') {
    navigator.vibrate(10);
    return;
  }
  switchLabel().click();
}
