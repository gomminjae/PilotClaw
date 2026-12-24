const tapSlop = 10;
const tapInterval = 350;

function distance(a, b) {
  return Math.hypot(b.x - a.x, b.y - a.y);
}

function center(a, b) {
  return { x: (a.x + b.x) / 2, y: (a.y + b.y) / 2 };
}

function angle(a, b) {
  return Math.atan2(b.y - a.y, b.x - a.x) * 180 / Math.PI;
}

function listGesture(spec) {
  return spec.rowSwipe ?? spec.pullToRefresh;
}

function listGestureAllowed(spec, event) {
  const gesture = listGesture(spec);
  if (!gesture) return true;
  if (event.target.closest("input, textarea, select, .web-view")) return false;
  const viewport = event.target.closest(".scroll-viewport");
  if (Number(viewport?.dataset.listScrollId) !== gesture.scrollID) return false;
  return !spec.pullToRefresh || viewport.hasAttribute("data-pull-at-top");
}

function matchesListDirection(spec, start, current) {
  const x = current.x - start.x;
  const y = current.y - start.y;
  if (spec.rowSwipe) {
    return Math.abs(x) > Math.abs(y) && (x < 0 ? spec.rowSwipe.left : spec.rowSwipe.right);
  }
  return y > Math.abs(x);
}

export function installGestures(device, canvas, width, height, findRegions, dispatch, controlAt) {
  let active;
  let suppressClick = false;
  let tapSeries;
  let tapTimer;

  function point(event) {
    const bounds = canvas.getBoundingClientRect();
    return {
      x: (event.clientX - bounds.left) * width / bounds.width,
      y: (event.clientY - bounds.top) * height / bounds.height,
      timestamp: event.timeStamp,
    };
  }

  function send(candidate, phase, start, current, metrics = {}) {
    const { id, left, top, width, height } = candidate;
    const group = candidate.spec.drag?.dropGroup ?? candidate.spec.longPress?.dropGroup;
    const target = group === undefined || phase === "cancelled" ? undefined
      : findRegions(current.x, current.y).find(({ spec }) => spec.dropTarget?.group === group);
    const dropTarget = target && { id: target.id, x: current.x - target.left, y: current.y - target.top,
      belowMidline: current.y > target.top + target.height / 2 };
    dispatch(id, {
      phase, left, top, width, height, startX: start.x, startY: start.y,
      x: current.x, y: current.y, time: (performance.timeOrigin + current.timestamp) / 1000,
      velocityX: metrics.velocityX ?? 0, velocityY: metrics.velocityY ?? 0,
      scale: metrics.scale ?? 1, rotation: metrics.rotation ?? 0, scalarVelocity: metrics.scalarVelocity ?? 0, dropTarget,
    });
  }

  function clearTapSeries() {
    clearTimeout(tapTimer);
    tapSeries = undefined;
  }

  function stopCandidate(sequence, candidate, current, released = false) {
    clearTimeout(candidate.timer);
    if (candidate.pressing) {
      send(candidate, released ? "released" : "cancelled", sequence.start, current);
      candidate.pressing = false;
    }
    candidate.failed = true;
  }

  function recognize(sequence, candidate, current) {
    if (candidate.recognized) return true;
    if (candidate.failed) return false;
    if (candidate.priority !== "simultaneous") {
      if (sequence.winner && sequence.winner !== candidate) return false;
      sequence.winner = candidate;
      if (candidate.priority !== "passive") suppressClick = true;
      for (const other of sequence.candidates) {
        if (other !== candidate && other.priority !== "simultaneous") stopCandidate(sequence, other, current);
      }
    }
    candidate.recognized = true;
    return true;
  }

  function armPress(sequence, candidate) {
    const { minimumDuration, reportsPressing } = candidate.spec.longPress;
    if (reportsPressing) {
      candidate.pressing = true;
      send(candidate, "began", sequence.start, sequence.start);
    }
    candidate.timer = setTimeout(() => {
      if (active !== sequence || !recognize(sequence, candidate, sequence.current)) return;
      clearTapSeries();
      send(candidate, "recognized", sequence.start, { ...sequence.current, timestamp: performance.now() });
    }, minimumDuration * 1000);
  }

  function discreteTap(sequence, current) {
    const taps = sequence.candidates.filter((candidate) => candidate.spec.tap && !candidate.failed &&
      (candidate.priority !== "normal" || !sequence.control));
    const previous = tapSeries;
    clearTapSeries();
    const key = taps.map(({ id }) => id).join("/");
    const sameSeries = previous && previous.key === key &&
      current.timestamp - previous.current.timestamp <= tapInterval && distance(previous.current, current) <= tapSlop;
    if (!sameSeries && previous?.commit) {
      const currentClick = suppressClick;
      previous.commit();
      suppressClick = currentClick;
    }
    if (!taps.length) return;
    const count = sameSeries ? previous.count + 1 : 1;
    const winner = taps.find((candidate) => candidate.priority !== "simultaneous" && candidate.spec.tap.count === count);
    const waiting = taps.some((candidate) => candidate.priority !== "simultaneous" && candidate.spec.tap.count > count);

    for (const candidate of taps) {
      if (candidate.priority === "simultaneous" && candidate.spec.tap.count === count) {
        send(candidate, "ended", sequence.start, current);
      }
    }
    const fire = () => {
      if (winner && recognize(sequence, winner, current)) send(winner, "ended", sequence.start, current);
    };
    if (waiting) {
      const intercepted = winner || taps.some((candidate) => candidate.priority === "high");
      if (intercepted) suppressClick = true;
      const commit = () => {
        if (winner) fire();
        else if (intercepted && sequence.control?.isConnected) sequence.control.click();
      };
      tapSeries = { key, count, current, commit };
      tapTimer = setTimeout(() => {
        clearTapSeries();
        commit();
        suppressClick = false;
      }, tapInterval);
    } else {
      fire();
      if (taps.some((candidate) => candidate.priority === "simultaneous" && candidate.spec.tap.count > count)) {
        tapSeries = { key, count, current };
        tapTimer = setTimeout(clearTapSeries, tapInterval);
      }
    }
  }

  function recognizeSwipe(sequence, current) {
    const x = current.x - sequence.start.x;
    const y = current.y - sequence.start.y;
    if (Math.hypot(x, y) < 44 || current.timestamp - sequence.start.timestamp > 500) return;
    const direction = Math.abs(x) >= Math.abs(y) ? (x >= 0 ? 1 : 2) : (y < 0 ? 4 : 8);
    for (const candidate of sequence.candidates) {
      if (candidate.spec.swipe && (candidate.spec.swipe.directions & direction) &&
          recognize(sequence, candidate, current)) {
        send(candidate, "ended", sequence.start, current);
      }
    }
  }

  function beginPair(sequence, current, pointer) {
    const first = sequence.current;
    const hits = new Set(findRegions(current.x, current.y).map(({ id }) => id));
    const candidates = sequence.candidates.filter((candidate) => (candidate.spec.magnify || candidate.spec.rotate) &&
      hits.has(candidate.id));
    if (sequence.winner || !candidates.length || distance(first, current) < 1) return false;
    for (const candidate of sequence.candidates) {
      if (!candidates.includes(candidate)) stopCandidate(sequence, candidate, current);
    }
    clearTapSeries();
    suppressClick = true;
    const origin = { ...center(first, current), timestamp: current.timestamp };
    sequence.pair = {
      pointer, second: current, origin, candidates, previousAngle: angle(first, current),
      initialDistance: distance(first, current), scale: 1, rotation: 0, timestamp: current.timestamp,
    };
    return true;
  }

  function updatePair(sequence, phase, timestamp) {
    const pair = sequence.pair;
    const current = { ...center(sequence.current, pair.second), timestamp };
    const scale = distance(sequence.current, pair.second) / pair.initialDistance;
    const direction = angle(sequence.current, pair.second);
    const rotation = pair.rotation + ((direction - pair.previousAngle + 540) % 360 - 180);
    const dt = (timestamp - pair.timestamp) / 1000;
    for (const candidate of pair.candidates) {
      const zoom = candidate.spec.magnify;
      const exceeded = zoom ? Math.abs(scale - 1) >= zoom.minimumScaleDelta
        : Math.abs(rotation) >= candidate.spec.rotate.minimumAngleDelta;
      if (phase === "ended" ? !candidate.recognized : !exceeded && !candidate.recognized) continue;
      if (!recognize(sequence, candidate, current)) continue;
      const delta = zoom ? scale - pair.scale : rotation - pair.rotation;
      send(candidate, phase, pair.origin, current, { scale, rotation, scalarVelocity: dt > 0 ? delta / dt : 0 });
    }
    Object.assign(pair, { scale, rotation, previousAngle: direction, timestamp });
  }

  function sendPending(sequence) {
    if (sequence.frame !== undefined) cancelAnimationFrame(sequence.frame);
    sequence.frame = undefined;
    if (!sequence.pending) return;
    sequence.pending = false;
    if (sequence.pair) {
      const time = Math.max(sequence.current.timestamp, sequence.pair.second.timestamp);
      updatePair(sequence, "changed", time);
      return;
    }
    for (const candidate of sequence.candidates) {
      if (candidate.recognized && (candidate.spec.drag || candidate.spec.pullToRefresh || candidate.spec.longPress?.reportsMovement)) {
        send(candidate, "changed", sequence.start, sequence.current, sequence.velocity);
      }
    }
  }

  function capture(event) {
    device.setPointerCapture(event.pointerId);
  }

  device.addEventListener("pointerdown", (event) => {
    if (!active && event.isPrimary && event.button === 0) suppressClick = false;
    if (event.button !== 0 || !device.hasAttribute("data-drag-gestures")) return;
    if (event.target.closest('input[type="range"]:enabled')) return;
    const start = point(event);
    if (active) {
      if (event.pointerType === "touch" && active.pointerType === "touch" && !active.pair &&
          beginPair(active, start, event.pointerId)) capture(event);
      return;
    }
    if (!event.isPrimary) return;
    const candidates = findRegions(start.x, start.y)
      .filter(({ spec }) => !spec.dropTarget)
      .filter((candidate) => !candidate.contextMenu || event.pointerType === "touch")
      .filter(({ spec }) => listGestureAllowed(spec, event))
      .sort((a, b) => Number(b.priority === "high") - Number(a.priority === "high"));
    if (!candidates.length) return;
    const control = controlAt(start.x, start.y);
    const startedOnHandle = event.target.closest(".gesture-surface") !== null;
    const sequence = { pointer: event.pointerId, pointerType: event.pointerType, control, start, current: start,
      candidates, startedOnHandle };
    active = sequence;
    for (const candidate of candidates) {
      if (candidate.spec.longPress) armPress(sequence, candidate);
    }
  }, true);

  function preventNativeDrag(event) {
    if (active?.startedOnHandle || active?.candidates.some(({ spec }) => listGesture(spec))) event.preventDefault();
  }

  addEventListener("selectstart", preventNativeDrag, true);
  addEventListener("dragstart", preventNativeDrag, true);
  device.addEventListener("touchmove", (event) => {
    if (active?.pointerType === "touch" && active.candidates.some(({ recognized, spec }) =>
      recognized && spec.longPress?.reportsMovement)) event.preventDefault();
  }, { capture: true, passive: false });

  addEventListener("pointermove", (event) => {
    const sequence = active;
    if (!sequence || (event.pointerId !== sequence.pointer && event.pointerId !== sequence.pair?.pointer)) return;
    const current = point(event);
    if (sequence.pair) {
      if (event.pointerId === sequence.pointer) sequence.current = current;
      else sequence.pair.second = current;
    } else {
      const previous = sequence.current;
      sequence.current = current;
      const dt = (current.timestamp - previous.timestamp) / 1000;
      sequence.velocity = dt > 0 ? { velocityX: (current.x - previous.x) / dt, velocityY: (current.y - previous.y) / dt } : {};
      const movement = distance(sequence.start, current);
      if (movement > tapSlop) sequence.moved = true;
      for (const candidate of sequence.candidates) {
        if (candidate.spec.longPress && !candidate.recognized &&
            movement > candidate.spec.longPress.maximumDistance) stopCandidate(sequence, candidate, current);
        const list = listGesture(candidate.spec);
        if (candidate.recognized || candidate.failed) continue;
        if (list) {
          if (!sequence.moved) continue;
          if (!matchesListDirection(candidate.spec, sequence.start, current)) {
            candidate.failed = true;
            continue;
          }
        } else if (!candidate.spec.drag || movement < candidate.spec.drag.minimumDistance) continue;
        if (recognize(sequence, candidate, current)) {
          clearTapSeries();
          capture(event);
        }
      }
    }
    if (!sequence.pair && !sequence.candidates.some(({ recognized, spec }) =>
      recognized && (spec.drag || listGesture(spec) || spec.longPress?.reportsMovement))) return;
    event.preventDefault();
    sequence.pending = true;
    sequence.frame ??= requestAnimationFrame(() => sendPending(sequence));
  }, { capture: true, passive: false });

  function cancelSequence(sequence, current) {
    cancelAnimationFrame(sequence.frame);
    clearTapSeries();
    for (const candidate of sequence.candidates) {
      if (candidate.recognized &&
          (candidate.spec.drag || candidate.spec.magnify || candidate.spec.rotate || candidate.spec.pullToRefresh)) {
        send(candidate, "cancelled", sequence.pair?.origin ?? sequence.start, current);
      }
      stopCandidate(sequence, candidate, current);
    }
  }

  function finish(event, ended) {
    const sequence = active;
    if (!sequence || (event.pointerId !== sequence.pointer && event.pointerId !== sequence.pair?.pointer)) return;
    const current = point(event);
    active = undefined;
    if (!ended) {
      cancelSequence(sequence, current);
      return;
    }
    sendPending(sequence);
    if (sequence.pair) {
      if (event.pointerId === sequence.pointer) sequence.current = current;
      else sequence.pair.second = current;
      updatePair(sequence, "ended", current.timestamp);
    } else {
      recognizeSwipe(sequence, current);
      const drags = sequence.candidates.filter(({ recognized, spec }) => recognized && (spec.drag || listGesture(spec)));
      for (const candidate of drags) {
        if (listGesture(candidate.spec) && !matchesListDirection(candidate.spec, sequence.start, current)) {
          if (candidate.spec.pullToRefresh) send(candidate, "cancelled", sequence.start, current);
          continue;
        }
        const resting = current.timestamp - sequence.current.timestamp > 80;
        send(candidate, "ended", sequence.start, current, resting ? {} : sequence.velocity);
      }
      if (!sequence.winner && !drags.length && !sequence.moved && distance(sequence.start, current) <= tapSlop) {
        discreteTap(sequence, current);
      }
    }
    for (const candidate of sequence.candidates) {
      if (candidate.spec.longPress) stopCandidate(sequence, candidate, current, true);
    }
  }

  addEventListener("pointerup", (event) => finish(event, true), true);
  addEventListener("pointercancel", (event) => finish(event, false), true);
  device.addEventListener("lostpointercapture", (event) => {
    if (event.target === device) finish(event, false);
  });
  addEventListener("blur", () => {
    if (active) cancelSequence(active, active.current);
    active = undefined;
    clearTapSeries();
    suppressClick = false;
  });
  device.addEventListener("click", (event) => {
    if (!suppressClick || event.detail === 0) return;
    suppressClick = false;
    event.preventDefault();
    event.stopImmediatePropagation();
  }, true);
  device.addEventListener("contextmenu", (event) => {
    if (active?.candidates.some((candidate) => candidate.spec.longPress && !candidate.failed)) {
      event.preventDefault();
      return;
    }
    const location = point(event);
    const candidate = findRegions(location.x, location.y).find((region) => region.contextMenu);
    if (candidate) {
      event.preventDefault();
      send(candidate, "recognized", location, location);
    }
  }, true);
  function openContextFromControl(event) {
    const id = event.target.dataset.contextMenu;
    if (id === undefined) return;
    event.preventDefault();
    if (event.repeat) return;
    const bounds = event.target.getBoundingClientRect();
    const start = point({ clientX: bounds.left, clientY: bounds.top, timeStamp: event.timeStamp });
    const end = point({ clientX: bounds.right, clientY: bounds.bottom, timeStamp: event.timeStamp });
    send({ id: Number(id), left: start.x, top: start.y, width: end.x - start.x, height: end.y - start.y },
      "recognized", start, start);
  }
  device.addEventListener("keydown", (event) => {
    if (["Enter", " ", "ContextMenu"].includes(event.key) || event.shiftKey && event.key === "F10") {
      openContextFromControl(event);
    }
  });
  device.addEventListener("click", (event) => {
    if (event.detail === 0) openContextFromControl(event);
  });
}
