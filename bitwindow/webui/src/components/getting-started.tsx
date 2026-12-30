'use client';

import { useState } from 'react';
import { NicknameGuide } from '@/components/bitnames';
import { useGetCoins } from '@/components/faucet';
import { useHomePanels } from '@/components/home-panels';
import { FieldButton } from '@/components/modern/field';
import { SectionHead, StatCard } from '@/components/modern/parts';
import { MovePanel } from '@/components/sidechain-move';
import { useAppRouter } from '@/lib/app-router';
import { bitnamesPath, closeGettingStarted, showGettingStarted } from '@/lib/bitnames';
import { useYourNames } from '@/lib/bitnames-queries';

const thunderSlot = 9;
const startersPath = '/sidechains?view=starters';

/** The first steps of a new wallet on Home. It shows until the user has a nickname or closes it. */
export function GettingStarted() {
  const router = useAppRouter();
  const panels = useHomePanels();
  const coins = useGetCoins();
  const yours = useYourNames();
  const [closed, setClosed] = useState(false);
  const hasNickname = yours.data?.names.some((n) => n.state.kind !== 'lost') ?? true;
  if (closed || !showGettingStarted(localStorage, hasNickname)) {
    return null;
  }
  const close = () => {
    closeGettingStarted(localStorage);
    setClosed(true);
  };
  return (
    <section aria-label="Getting started" className="flex flex-col gap-4 text-left">
      <SectionHead title="Getting started" actions={<FieldButton icon="x" label="Close" onClick={close} />} />
      <div className="grid grid-cols-2 gap-4 sm:grid-cols-4">
        <StatCard
          title="Claim your nickname"
          icon="atSign"
          detail="Your name on BitNames"
          onClick={() =>
            panels.show((closePanel) => (
              <NicknameGuide
                onClose={closePanel}
                onFind={() => {
                  closePanel();
                  router.push(bitnamesPath({ kind: 'home', find: true }));
                }}
              />
            ))
          }
        />
        <StatCard
          title="Get test coins"
          icon="arrowDown"
          detail="Free coins from the faucet"
          onClick={coins.shown && !coins.claiming ? () => void coins.claim() : null}
        />
        <StatCard
          title="Deposit to Thunder"
          icon="arrowRightLeft"
          detail="Move coins to a sidechain"
          onClick={() => panels.show((closePanel) => <MovePanel slot={thunderSlot} withdraw={false} onClose={closePanel} />, true)}
        />
        <StatCard
          title="Save recovery words"
          icon="shield"
          detail="Needs your passkey to view"
          onClick={() => router.push(startersPath)}
        />
      </div>
    </section>
  );
}
