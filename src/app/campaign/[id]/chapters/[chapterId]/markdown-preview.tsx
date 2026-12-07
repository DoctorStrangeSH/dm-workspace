'use client'

import ReactMarkdown from 'react-markdown'
import remarkGfm from 'remark-gfm'
import Link from 'next/link'
import type { Element, Root, Text } from 'hast'
import { useT } from '@/lib/i18n'
import { cn } from '@/lib/utils'

interface Props {
  content: string
  campaignId?: string
  entityMap?: Record<string, string>
  className?: string
  openEntityInNewTab?: boolean
}

function rehypeWikilinks({
  campaignId,
  entityMap,
  missingTitle,
}: Pick<Props, 'campaignId' | 'entityMap'> & { missingTitle: string }) {
  function transform(parent: Root | Element): void {
    parent.children = parent.children.flatMap<(typeof parent.children)[number]>((node) => {
      if (node.type === 'element' && !['a', 'code', 'pre'].includes(node.tagName)) {
        transform(node)
      }
      if (node.type !== 'text') return [node]

      const parts: (Text | Element)[] = []
      let offset = 0
      for (const match of node.value.matchAll(/\[\[([^\]\n]+)\]\]/g)) {
        const name = match[1].trim()
        if (!name) continue
        if (match.index > offset) {
          parts.push({ type: 'text', value: node.value.slice(offset, match.index) })
        }
        const entityId = entityMap && Object.hasOwn(entityMap, name) ? entityMap[name] : undefined
        const href = campaignId && entityId ? `/campaign/${campaignId}/entities/${entityId}` : null
        parts.push({
          type: 'element',
          tagName: href ? 'a' : 'span',
          properties: href
            ? { href, className: ['entity-link'] }
            : { className: ['entity-link', 'entity-link-missing'], title: missingTitle },
          children: [{ type: 'text', value: name }],
        })
        offset = match.index + match[0].length
      }

      if (parts.length === 0) return [node]
      if (offset < node.value.length) parts.push({ type: 'text', value: node.value.slice(offset) })
      return parts
    })
  }

  return (tree: Root) => transform(tree)
}

export default function MarkdownPreview({
  content,
  campaignId,
  entityMap,
  className,
  openEntityInNewTab = false,
}: Props) {
  const t = useT()

  return (
    <div className={cn('prose max-w-none', className)}>
      <ReactMarkdown
        remarkPlugins={[remarkGfm]}
        rehypePlugins={[
          [
            rehypeWikilinks,
            { campaignId, entityMap, missingTitle: t('chapters.wikilink.missing') },
          ],
        ]}
        skipHtml
        components={{
          a: ({ node: _node, children, href, className, ...rest }) => {
            if (href && className === 'entity-link' && !openEntityInNewTab) {
              return (
                <Link href={href} className={className}>
                  {children}
                </Link>
              )
            }

            return (
              <a
                href={href}
                className={className}
                target="_blank"
                rel="noopener noreferrer"
                {...rest}
              >
                {children}
              </a>
            )
          },
        }}
      >
        {content}
      </ReactMarkdown>
    </div>
  )
}
