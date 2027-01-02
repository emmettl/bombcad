kind: added

**Quick Estimate now treats a raised charge as an air burst.** Once a charge's centre stands more
than 0.40 m/kg^(1/3) above the ground (4 m for 1 t, 86 m for 10 kt), the estimate follows UFC
3-340-02's method for an air burst, read from the UFC's own chart data: at the foot of a wall, the
ground's reflected pressure, 1.5 to 3 times a surface burst's peak close in and near a surface
burst's far out; higher up a wall, close in, only the direct wave, about 0.7 of a surface burst's
peak, until the Mach front's triple point rises above it
([height of burst](../../height-of-burst.md)). Lower charges, including every sample scene, give
the same estimate as before. It errs high: against the full air model, converged on 5 mm cells, its ground peaks read about
1.35 to 1.4 times the model's (2.34 against 1.75 of a surface burst 2 m/kg^(1/3) up and 1 out;
2.27 against 1.63 under the Mach front at 4 out), and still 12 to 20% high once the model's weak
direct wave is allowed for. The live drag's preview still takes a surface burst while the charge
moves.
