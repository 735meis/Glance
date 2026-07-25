"use client";

import { useEffect } from "react";

export function PWARegister() {
  useEffect(() => {
    if ("serviceWorker" in navigator) {
      navigator.serviceWorker.register("/sw.js").catch(() => {
        // The landing page remains fully usable if installation is unavailable.
      });
    }
  }, []);

  return null;
}
