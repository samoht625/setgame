import React from 'react'

type Props = { children: React.ReactNode; resetKey?: string }

/** Keeps a crash in one part of the page from leaving it blank. */
export default class ErrorBoundary extends React.Component<Props, { failed: boolean }> {
  state = { failed: false }

  static getDerivedStateFromError() {
    return { failed: true }
  }

  componentDidUpdate(previous: Props) {
    if (this.state.failed && previous.resetKey !== this.props.resetKey) this.setState({ failed: false })
  }

  componentDidCatch(error: unknown) {
    console.error(error)
  }

  render() {
    if (!this.state.failed) return this.props.children
    return (
      <div role="alert" className="mx-auto max-w-sm p-8 text-center text-neutral-900 dark:text-neutral-100">
        <p className="text-sm font-medium">Something went wrong.</p>
        <button
          type="button"
          onClick={() => window.location.reload()}
          className="mt-4 rounded-lg bg-neutral-900 px-4 py-2 text-sm font-medium text-white dark:bg-neutral-100 dark:text-neutral-900"
        >
          Reload
        </button>
      </div>
    )
  }
}
