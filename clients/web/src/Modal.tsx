import { useEffect, useRef, type ReactNode } from "react";
import { X } from "lucide-react";

export function Modal({ title, children, close }: {title: string; children: ReactNode; close: () => void}) {
  const ref = useRef<HTMLDialogElement>(null);
  useEffect(() => {
    const dialog = ref.current!;
    dialog.showModal();
    return () => dialog.close();
  }, []);
  return <dialog ref={ref} aria-label={title} onCancel={event => { event.preventDefault(); close(); }} onClick={e => {
    if (e.target === e.currentTarget) close();
  }}>
    <div className="modal">
      <button aria-label="Хаах" className="close" onClick={close}><X /></button>
      {children}
    </div>
  </dialog>;
}
