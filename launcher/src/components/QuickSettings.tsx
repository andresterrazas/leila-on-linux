import { SlidersHorizontal } from "lucide-react";
import { Options, Report } from "../lib/api";

type Pick<T> = { value: T; label: string; disabled?: boolean };

function Line<T extends string | boolean>({ label, value, picks, onPick, disabled }: { label: string; value: T; picks: Pick<T>[]; onPick: (v: T) => void; disabled?: boolean }) {
  return (
    <div className="quick-line">
      <span>{label}</span>
      <div className="quick-picks">
        {picks.map((p) => (
          <button key={String(p.value)} aria-pressed={p.value === value} disabled={disabled || p.disabled} onClick={() => onPick(p.value)}>
            {p.label}
          </button>
        ))}
      </div>
    </div>
  );
}

export function QuickSettings({
  options,
  report,
  locked,
  onChange,
  onPreset,
  onMore,
}: {
  options: Options;
  report: Report | null;
  locked: boolean;
  onChange: (o: Options) => void;
  onPreset: (name: string) => void;
  onMore: () => void;
}) {
  const o = options;
  const gpu = report?.specs.gpu;
  const rtx = Boolean(gpu && gpu.vendor === "NVIDIA" && gpu.name.toUpperCase().includes("RTX"));
  const dlssFrames = Boolean(gpu && /RTX\s*(20|30|40|50)\d\d/i.test(gpu.name));
  const set = (patch: Partial<Options>) => onChange({ ...o, ...patch });
  const preset = ["low", "medium", "high"].includes(o.preset) ? o.preset : "custom";
  const onOff: Pick<boolean>[] = [
    { value: true, label: "On" },
    { value: false, label: "Off" },
  ];

  return (
    <aside className="quick-panel">
      <header>
        <SlidersHorizontal size={14} />
        <strong>Quick settings</strong>
        <button className="quick-more" onClick={onMore}>
          All settings
        </button>
      </header>
      <Line
        label="Controls"
        value={o.mouseKeyboard}
        disabled={locked}
        onPick={(v) => set({ mouseKeyboard: v })}
        picks={[
          { value: true, label: "Keyboard + mouse" },
          { value: false, label: "Controller" },
        ]}
      />
      <Line
        label="Graphics"
        value={preset}
        disabled={locked}
        onPick={(v) => v !== "custom" && onPreset(v)}
        picks={[
          { value: "low", label: "Low" },
          { value: "medium", label: "Medium" },
          { value: "high", label: "High" },
        ]}
      />
      <Line
        label="DLSS"
        value={rtx ? o.dlss : "off"}
        disabled={locked || !rtx}
        onPick={(v) => set({ dlss: v, frameGen: v === "off" ? "off" : o.frameGen })}
        picks={[
          { value: "off", label: "Off" },
          { value: "quality", label: "Quality" },
          { value: "balanced", label: "Balanced" },
          { value: "performance", label: "Perf." },
        ]}
      />
      <Line
        label="Frame gen"
        value={o.frameGen}
        disabled={locked || !rtx || o.dlss === "off"}
        onPick={(v) => set({ frameGen: v })}
        picks={[
          { value: "off", label: "Off" },
          { value: "dlss", label: "DLSS", disabled: !dlssFrames },
          { value: "fsr", label: "FSR 3" },
        ]}
      />
      <Line label="Fullscreen" value={o.fullscreen} disabled={locked} onPick={(v) => set({ fullscreen: v })} picks={onOff} />
      <Line label="Mod menu" value={o.modMenu} disabled={locked} onPick={(v) => set({ modMenu: v })} picks={onOff} />
    </aside>
  );
}
