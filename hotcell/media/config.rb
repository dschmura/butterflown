# frozen_string_literal: true

# The media cell's ceiling: queue_wait + deadline + 1 (896 s) answers before the app's 900 s media timeout.
# Two workers, because one video encode can hold a worker for most of its deadline. /docs/developer/hot-cell
HotCell.limits concurrency: 2, queue_size: 4, queue_wait: 15, deadline: 880, memory: 2048 * 1024**2, file_size: 600 * 1024**2
