const maximumTimeout = 2 ** 31 - 1;

export function createTaskScheduler(runBatch) {
  const ready = [];
  const delayed = new Map();
  let turn;
  let disposed = false;

  const wake = (token) => {
    ready.push(token);
    turn ??= setTimeout(() => {
      turn = undefined;
      runBatch(ready.splice(0));
    }, 0);
  };

  return {
    imports: {
      schedule(token, delay) {
        if (disposed) return;
        if (delay <= 0) {
          wake(token);
          return;
        }
        const deadline = performance.now() + delay;
        const wait = () => {
          const remaining = deadline - performance.now();
          if (remaining > 0) {
            delayed.set(token, setTimeout(wait, Math.min(Math.ceil(remaining), maximumTimeout)));
          } else {
            delayed.delete(token);
            wake(token);
          }
        };
        wait();
      },
      cancel(token) {
        clearTimeout(delayed.get(token));
        delayed.delete(token);
        const index = ready.indexOf(token);
        if (index !== -1) ready.splice(index, 1);
        if (!ready.length) {
          clearTimeout(turn);
          turn = undefined;
        }
      },
    },
    dispose() {
      disposed = true;
      clearTimeout(turn);
      ready.length = 0;
      for (const timer of delayed.values()) clearTimeout(timer);
      delayed.clear();
    },
  };
}
