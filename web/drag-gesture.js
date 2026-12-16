export function installDragGestures(device, canvas, width, height, findRegion, dispatch) {
  let active;
  let suppressClick = false;

  const point = (event) => {
    const bounds = canvas.getBoundingClientRect();
    return {
      x: (event.clientX - bounds.left) * width / bounds.width,
      y: (event.clientY - bounds.top) * height / bounds.height,
    };
  };
  const send = (drag, next, ended) => dispatch(drag.id, {
    startX: drag.start.x - drag.left, startY: drag.start.y - drag.top,
    x: next.x - drag.left, y: next.y - drag.top, ended,
  });

  device.addEventListener("pointerdown", (event) => {
    if (!event.isPrimary || event.button !== 0 || active) return;
    suppressClick = false;
    if (!device.hasAttribute("data-drag-gestures")) return;
    const start = point(event);
    const region = findRegion(start.x, start.y);
    if (region) active = { ...region, start, pointer: event.pointerId, dragging: false };
  }, true);

  addEventListener("pointermove", (event) => {
    if (!active || event.pointerId !== active.pointer) return;
    const next = point(event);
    if (!active.dragging) {
      if (Math.hypot(next.x - active.start.x, next.y - active.start.y) < active.minimumDistance) return;
      active.dragging = true;
      suppressClick = true;
      device.setPointerCapture(event.pointerId);
    }
    event.preventDefault();
    active.next = next;
    if (active.frame !== undefined) return;
    active.frame = requestAnimationFrame(() => {
      active.frame = undefined;
      send(active, active.next, false);
    });
  }, { capture: true, passive: false });

  const finish = (event) => {
    if (!active || event.pointerId !== active.pointer) return;
    const drag = active;
    active = undefined;
    if (drag.frame !== undefined) cancelAnimationFrame(drag.frame);
    if (!drag.dragging || event.type !== "pointerup") return;
    if (drag.frame !== undefined) send(drag, drag.next, false);
    send(drag, point(event), true);
  };
  addEventListener("pointerup", finish, true);
  addEventListener("pointercancel", finish, true);
  device.addEventListener("lostpointercapture", (event) => {
    if (event.target === device) finish(event);
  });
  addEventListener("blur", () => {
    if (active?.frame !== undefined) cancelAnimationFrame(active.frame);
    active = undefined;
    suppressClick = false;
  });
  device.addEventListener("click", (event) => {
    if (!suppressClick || event.detail === 0) return;
    suppressClick = false;
    event.preventDefault();
    event.stopImmediatePropagation();
  }, true);
}
