import type { AnnouncementData } from "@/api";

import { Megaphone } from "lucide-react";
import ReactMarkdown from "react-markdown";
import rehypeSanitize from "rehype-sanitize";
import remarkGfm from "remark-gfm";

import { Card } from "@/components/ui/card";

interface AnnouncementBannerProps {
  announcement: AnnouncementData;
}

export const AnnouncementBanner = ({
  announcement,
}: AnnouncementBannerProps) => {
  if (!announcement.content) {
    return null;
  }

  return (
    <Card className="dash-notice">
      <Megaphone
        aria-hidden
        className="mt-[3px] shrink-0 text-warning-ink"
        size={15}
      />
      <div className="flex-1 min-w-0">
        <h2 className="sr-only">公告</h2>
        <div className="text-[var(--native-label)] text-default-700 break-words leading-relaxed">
          <ReactMarkdown
            components={{
              p: ({ children }) => <p className="mb-2 last:mb-0">{children}</p>,
              a: ({ children, href }) => (
                <a
                  className="text-primary-ink underline decoration-primary-line underline-offset-2 hover:decoration-current"
                  href={href}
                  rel="noopener noreferrer"
                  target="_blank"
                >
                  {children}
                </a>
              ),
              ul: ({ children }) => (
                <ul className="list-disc pl-5 space-y-1 mb-2 last:mb-0">
                  {children}
                </ul>
              ),
              ol: ({ children }) => (
                <ol className="list-decimal pl-5 space-y-1 mb-2 last:mb-0">
                  {children}
                </ol>
              ),
              code: ({ children }) => (
                <code className="font-mono rounded bg-content3 px-1 py-0.5 text-[0.92em]">
                  {children}
                </code>
              ),
              pre: ({ children }) => (
                <pre className="mb-2 font-mono overflow-x-auto rounded-md bg-content3 p-2.5 text-xs leading-relaxed">
                  {children}
                </pre>
              ),
              blockquote: ({ children }) => (
                <blockquote className="mb-2 border-l-2 border-border-strong pl-3 italic">
                  {children}
                </blockquote>
              ),
            }}
            rehypePlugins={[rehypeSanitize]}
            remarkPlugins={[remarkGfm]}
          >
            {announcement.content}
          </ReactMarkdown>
        </div>
      </div>
    </Card>
  );
};
