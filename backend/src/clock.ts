// Injectable clock so billing can be tested deterministically without sleeps.
export interface Clock {
  now(): number; // epoch milliseconds
}

export const systemClock: Clock = { now: () => Date.now() };

export class FakeClock implements Clock {
  constructor(private t = 1_700_000_000_000) {}
  now() {
    return this.t;
  }
  advance(ms: number) {
    this.t += ms;
  }
  advanceSeconds(s: number) {
    this.t += s * 1000;
  }
}
