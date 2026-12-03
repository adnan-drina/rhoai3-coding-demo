#!/bin/bash
# After an agent edits a GitOps YAML file, render its component with `oc kustomize` and tell the agent when it fails.
# Wired after file edits in .claude/settings.json: PostToolUse (Edit|Write|MultiEdit), which Cursor also runs.
# Never blocks: the edit has already happened. Exit 0 with no output when there is nothing to say.

input=$(cat)
file_path=$(echo "$input" | jq -r '.tool_input.file_path // .tool_input.path // .file_path // empty' 2>/dev/null)

# Only GitOps YAML files. oc is a documented prerequisite; without it there is nothing to run.
if [[ -z "$file_path" ]] || [[ "$file_path" != *gitops*/*.yaml ]] || ! command -v oc >/dev/null 2>&1; then
    exit 0
fi

# Find the nearest kustomization.yaml
dir=$(dirname "$file_path")
while [[ "$dir" != "/" ]] && [[ "$dir" != "." ]] && [[ ! -f "$dir/kustomization.yaml" ]]; do
    dir=$(dirname "$dir")
done

if [[ ! -f "$dir/kustomization.yaml" ]]; then
    exit 0
fi

if ! oc kustomize "$dir" > /dev/null 2>&1; then
    message="WARNING: oc kustomize failed for $dir after your edit. Run 'oc kustomize $dir' to see errors."
    # One object, two shapes: additional_context (Cursor) and hookSpecificOutput (Claude Code).
    jq -cn --arg m "$message" \
        '{additional_context: $m, hookSpecificOutput: {hookEventName: "PostToolUse", additionalContext: $m}}'
fi
exit 0
