## What I need

Confirm and cover the scheduler behavior for a call transcript answering a due ear prompt and for a Help tap. Preserve separate skill records. If a miss can be deferred by normal parking, guarantee an earlier return for assisted words. Persist the permanent speaking unlock when the engine first reaches 20 open words, even if the tab is not mounted.

## Why

#1384 items 1, 4 and 6. The speaking lane can observe progress and grade the turn, but cannot control scheduler intervals or observe every off-screen milestone.

## What I am using meanwhile

The feature calls `ProgressStore.answer(word, Skill.ear, ok: !help)` once per matched due listening word on Help or when the learner uses the word in a reply to the question. Echoes, questions and omitted words earn no listening grade. Mouth grading still requires actual learner speech. The tab and call remember observed unlocks through a progress setting. Package tests verify the writes with a recording fake.

## Order and branch

#1384, lane/feature_speaking/1384-calls.
