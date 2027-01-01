kind: changed

**Loading a new charge, grid or project no longer holds up the window while the blast's start is
solved.** The solver, including its one-dimensional spherical start, is now built in the
background, and the model is shown once it is ready; a run cannot start until then, as before. The
last 16 solved starts are kept, not 4, so going back to a recent setup does not solve it again.
Over the app's test suite on a Mac Studio, the time the main thread spent in stalls longer than
1 s fell from about 866 s to about 165 s, and the longest stall from 66 s to 35 s; what still holds
the main thread for that long has not yet been traced. The change was measured in the tests, not
checked by hand in the app.
