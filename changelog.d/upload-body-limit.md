### Security

- The shipped image refuses a request body over 1 GB (Thruster's `MAX_REQUEST_BODY`). Raise it in the `Dockerfile` if your app takes larger files.
