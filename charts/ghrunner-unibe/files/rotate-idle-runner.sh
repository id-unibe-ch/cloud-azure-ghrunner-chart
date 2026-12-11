#!/bin/sh
set -eu

scale_set=$(kubectl -n "$POD_NAMESPACE" get autoscalingrunnersets.actions.github.com "$RUNNER_SCALE_SET" -o json)
scale_set_uid=$(printf '%s' "$scale_set" | jq -er '
  select(.metadata.deletionTimestamp == null) | .metadata.uid
')

runner_set=$(kubectl -n "$POD_NAMESPACE" get ephemeralrunnersets.actions.github.com "$RUNNER_SCALE_SET" -o json)
runner_set_uid=$(printf '%s' "$runner_set" | jq -er --arg uid "$scale_set_uid" '
  select(.metadata.deletionTimestamp == null)
  | select(any(.metadata.ownerReferences[]?;
      .kind == "AutoscalingRunnerSet" and .uid == $uid and .controller == true))
  | .metadata.uid
')

runners=$(kubectl -n "$POD_NAMESPACE" get ephemeralrunners.actions.github.com -o json)
runner=$(printf '%s' "$runners" | jq -r --arg uid "$runner_set_uid" '
  [.items[]
    | select(.metadata.deletionTimestamp == null)
    | select(.status.phase == "Pending" and .status.ready == true and .status.runnerId > 0)
    | select((.status.jobRequestId // 0) == 0 and (.status.jobId // "") == "")
    | select(any(.metadata.ownerReferences[]?;
        .kind == "EphemeralRunnerSet" and .uid == $uid and .controller == true))
  ] | sort_by(.metadata.creationTimestamp) | first | .metadata.name // empty
')

if [ -z "$runner" ]; then
  echo "No idle runner to rotate in $POD_NAMESPACE/$RUNNER_SCALE_SET"
  exit 0
fi

echo "Rotating idle runner $POD_NAMESPACE/$runner"
kubectl -n "$POD_NAMESPACE" delete ephemeralrunners.actions.github.com "$runner" --wait=false
