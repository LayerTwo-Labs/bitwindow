# Truthcoin on regtest, in BitWindow

Activate Truthcoin on a private chain, fund it, create a market and trade,
inside BitWindow. BitWindow runs Bitcoin Core, the enforcer and the Truthcoin
node for you.

## 1. Switch to regtest

1. Open **Settings → Network**.
2. Under **Bitcoin network**, set **Network** to **Regtest**.
3. Confirm the switch. BitWindow restarts Bitcoin Core and the enforcer on an
   empty chain.

BitWindow must run in full mode (**Settings → Node mode**): light mode has no
enforcer on regtest. The dropdown is locked when your own `bitcoin.conf`
controls the network.

## 2. Mine blocks

Regtest has no miners, so you are the only one. BitWindow mines the first 101
blocks itself, so your wallet starts with spendable coins.

After that, press **New Block** in the status bar at the bottom to mine one
block to your wallet.

For many blocks, open the **Mining** tab and tick **Automatically find a new
block every**, with the seconds set to `1`. Untick it when you have enough.

**On screen:** the block height rises, and **Wallet** shows the first block
reward as spendable.

## The one-click way

Open **Regtest Scripts** and press **Run** on **Truthcoin Activity**. It does
steps 3 to 5 for you, then creates markets and trades in every block until you
press **Cancel**. Watch it in **Open Truthcoin → Markets**.

The steps below do the same by hand.

## 3. Activate Truthcoin

1. Open the menu **Work for Bitcoin → Sidechain Activation**.
2. Press **Propose New Sidechain**.
3. Set **Slot #** to `13` and **Title** to `Truthcoin`, then press
   **Propose Sidechain**.
4. Mine 12 blocks.

A block ACKs the proposal only when the enforcer's ACK policy is set. BitWindow
sets it only when a script on the **Regtest Scripts** page runs, so run
**Truthcoin Activity** once and cancel it if the proposal gets no votes.

**On screen:** the proposal shows under **Pending Sidechain Proposals** after
the first block, and its **Vote** count rises with each block. Then Truthcoin
moves to **Escrow Status (Active Sidechains)**, and the **Sidechains** tab
shows it in slot 13.

## 4. Start Truthcoin

In the **Sidechains** tab, press **Download** on the Truthcoin row, then
**Start**. The status goes from **Starting** to **Running**.

## 5. Deposit

1. Open the menu of the Truthcoin row and pick **Make deposit**.
2. Type a **Deposit Amount**, such as `10`, and press **Deposit**.
3. Mine 1 block.

**On screen:** the **Activity** tab lists the deposit and counts its
confirmations.

## 6. Mine Truthcoin blocks

Truthcoin gets a block when a mainchain block takes its bid.

1. Open the menu of the Truthcoin row and pick **Open Truthcoin**.
2. Open **Parent Chain → BMM** and press **Start auto-bidding**.
3. Mine 52 blocks. A deposit is spendable after 50 mainchain blocks.

**On screen:** the BMM tab lists each bid as **Connected**, the Truthcoin block
height rises, and the Truthcoin home page shows the deposit as your balance.

With auto-bidding on, mining 2 blocks confirms a Truthcoin transaction: the
first block takes the bid that holds it.

## 7. Create a market

1. In Truthcoin, open **Markets** and press **Create market**.
2. Under **Question**, type a **Title** and a **Resolution text**.
3. Under **Decisions**, press **Add New Decision** and type its **Header**.
4. Under **Liquidity and fee**, press **Calculate cost**.
5. Press **Create market** and confirm.
6. Mine 2 blocks.

**On screen:** the **Markets** tab lists the new market.

## 8. Trade

1. Open the market.
2. Pick an outcome, type the **Shares to buy**, and press **Buy**.
3. Check the trade and press **Confirm buy**.
4. Mine 2 blocks.

**On screen:** **Outcome prices** shows the new price, the chart shows the
trade, and **Portfolio** shows the position.

Buy the other outcome, or sell from **Your positions in this market**, to move
the price both ways.

## Voting

On regtest BitWindow starts Truthcoin with voting periods of 130 Truthcoin
blocks, instead of a calendar quarter, and gives all the votecoin to whoever
mines the first Truthcoin block. That is you, so your wallet can vote in the
**Voting** tab.

A sealed ballot counts only after you reveal it. The reveal window is the 10
Truthcoin blocks after the period ends.

This needs Truthcoin 1.0.0 or later, and a Truthcoin chain that started with
it. A Truthcoin binary older than 1.0.0 does not start on regtest, because it
rejects `--genesis-reputation-to-miner`. On an older chain, reset first
(**Regtest Scripts → Reset Environment**).

## If something does not show

| Symptom | Fix |
| --- | --- |
| Slot 13 stays a proposal | The ACK policy is not set: see step 3. |
| A bid stays **Waiting for a miner** | Mine 1 block. |
| A bid is **Not included** | Check that the wallet in the BMM tab holds coins, then mine again. |
| A transaction is rejected as a double spend | Mine 2 blocks, then send it again. |
| You want a clean chain | **Settings → Reset**, with **Blockchain data** picked. |
