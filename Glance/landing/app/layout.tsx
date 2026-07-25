import type { Metadata } from "next";
import { headers } from "next/headers";
import "./globals.css";
import { PWARegister } from "./pwa-register";

export async function generateMetadata(): Promise<Metadata> {
  const requestHeaders = await headers();
  const host = requestHeaders.get("x-forwarded-host") ?? requestHeaders.get("host") ?? "localhost:3000";
  const protocol = requestHeaders.get("x-forwarded-proto") ?? (host.startsWith("localhost") ? "http" : "https");
  const metadataBase = new URL(`${protocol}://${host}`);

  return {
    metadataBase,
    title: "Glance — Ask what matters",
    description:
      "A private visual assistant powered by Gemma 3n on iPhone. Ask a precise question and hear one clear answer—fully offline.",
    applicationName: "Glance",
    manifest: "/manifest.webmanifest",
    icons: {
      icon: "/favicon.svg",
      shortcut: "/favicon.svg",
    },
    openGraph: {
      type: "website",
      title: "Glance — Ask what matters",
      description: "Ask what matters. Hear one clear answer, powered fully offline by Gemma 3n.",
      images: [
        {
          url: "/og.png",
          width: 1732,
          height: 909,
          alt: "Glance. Ask what matters. Hear one clear answer.",
        },
      ],
    },
    twitter: {
      card: "summary_large_image",
      title: "Glance — Ask what matters",
      description: "Ask what matters. Hear one clear answer, powered fully offline by Gemma 3n.",
      images: ["/og.png"],
    },
  };
}

export default function RootLayout({
  children,
}: Readonly<{
  children: React.ReactNode;
}>) {
  return (
    <html lang="en">
      <body>
        <a className="skip-link" href="#top">
          Skip to content
        </a>
        {children}
        <PWARegister />
      </body>
    </html>
  );
}
