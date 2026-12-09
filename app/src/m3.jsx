// Thin React bindings for the official Material 3 web components
// (@material/web). React 18 sets attributes on custom elements but does not
// bind their properties, class names or custom events, so every component
// below syncs those through a ref and listens for native events.
import { createElement, useEffect, useRef } from "react";

const h = createElement;

function useHostEvent(ref, type, handler) {
  const latest = useRef(handler);
  latest.current = handler;

  useEffect(() => {
    const host = ref.current;
    if (!host) return undefined;
    const listener = (event) => latest.current?.(event, host);
    host.addEventListener(type, listener);
    return () => host.removeEventListener(type, listener);
  }, [ref, type]);
}

function useHostClass(ref, className) {
  useEffect(() => {
    const host = ref.current;
    if (host) host.className = className || "";
  }, [ref, className]);
}

export function Icon({ name, className, ...rest }) {
  const ref = useRef(null);
  useHostClass(ref, className);
  return h("md-icon", { ref, ...rest }, name);
}

export function Button({
  variant = "filled",
  icon,
  onClick,
  disabled = false,
  className,
  children,
  ...rest
}) {
  const ref = useRef(null);
  useHostEvent(ref, "click", onClick);
  useHostClass(ref, className);
  return h(
    `md-${variant}-button`,
    { ref, disabled: disabled ? "" : undefined, ...rest },
    icon ? h("md-icon", { slot: "icon", key: "icon" }, icon) : null,
    children
  );
}

export function IconButton({
  variant = "",
  icon,
  label,
  onClick,
  disabled = false,
  className,
  ...rest
}) {
  const ref = useRef(null);
  useHostEvent(ref, "click", onClick);
  useHostClass(ref, className);
  const tag = variant ? `md-${variant}-icon-button` : "md-icon-button";
  return h(
    tag,
    { ref, "aria-label": label, disabled: disabled ? "" : undefined, ...rest },
    h("md-icon", null, icon)
  );
}

export function ListItem({
  icon,
  active = false,
  onClick,
  children,
  className = "",
  ...rest
}) {
  const ref = useRef(null);
  useHostEvent(ref, "click", onClick);
  const classes = ["nav-item", active ? "active" : "", className].filter(Boolean).join(" ");
  useHostClass(ref, classes);
  const label = typeof children === "string" ? children : undefined;

  // md-list-item renders its interactive element inside a shadow root with
  // role="listitem" and does not forward the host label, so name the inner
  // element once Lit has rendered it.
  useEffect(() => {
    const host = ref.current;
    if (!host || !label) return undefined;
    let cancelled = false;
    const apply = () => {
      if (cancelled) return;
      host.shadowRoot
        ?.querySelector('[role="listitem"]')
        ?.setAttribute("aria-label", label);
    };
    apply();
    host.updateComplete?.then(apply);
    return () => {
      cancelled = true;
    };
  }, [label]);

  return h(
    "md-list-item",
    {
      ref,
      type: "button",
      "aria-current": active ? "page" : undefined,
      ...rest,
    },
    icon ? h("md-icon", { slot: "start" }, icon) : null,
    children
  );
}

export function List({ className, children, ...rest }) {
  const ref = useRef(null);
  useHostClass(ref, className);
  return h("md-list", { ref, ...rest }, children);
}

export function TextField({ value, onValue, className, ...rest }) {
  const ref = useRef(null);
  useHostClass(ref, className);
  useHostEvent(ref, "input", (event, host) => onValue?.(host.value, event));

  useEffect(() => {
    const host = ref.current;
    if (host && host.value !== value) host.value = value ?? "";
  }, [value]);

  return h("md-outlined-text-field", { ref, ...rest });
}

export function Select({ value, onChange, options, className, ...rest }) {
  const ref = useRef(null);
  useHostClass(ref, className);
  useHostEvent(ref, "change", (event, host) => onChange?.(host.value, event));

  useEffect(() => {
    const host = ref.current;
    if (host && host.value !== (value ?? "")) host.value = value ?? "";
  }, [value]);

  return h(
    "md-outlined-select",
    { ref, ...rest },
    options.map((option) =>
      h(
        "md-select-option",
        {
          key: option.value,
          value: option.value,
          selected: option.value === value ? "" : undefined,
        },
        // The select reads the label from the slotted content of the
        // "headline" slot; there is no `headline` attribute.
        h("div", { slot: "headline" }, option.label)
      )
    )
  );
}

export function Switch({ selected, onChange, className, ...rest }) {
  const ref = useRef(null);
  useHostClass(ref, className);
  useHostEvent(ref, "change", (event, host) => onChange?.(host.selected, event));

  useEffect(() => {
    const host = ref.current;
    if (host) host.selected = !!selected;
  }, [selected]);

  return h("md-switch", { ref, ...rest });
}

export function Card({ variant = "outlined", className, children, ...rest }) {
  const ref = useRef(null);
  useHostClass(ref, className);
  return h(`md-${variant}-card`, { ref, ...rest }, children);
}

export function Divider({ className, ...rest }) {
  const ref = useRef(null);
  useHostClass(ref, className);
  return h("md-divider", { ref, ...rest });
}

export function LinearProgress({ className, ...rest }) {
  const ref = useRef(null);
  useHostClass(ref, className);
  return h("md-linear-progress", { ref, ...rest });
}
