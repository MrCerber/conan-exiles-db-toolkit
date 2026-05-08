.print ''
.print '=== [4] Removing bedrolls ==='
DELETE FROM properties WHERE name IN (
    'BP_PL_Bedroll_Fiber_C.HasHitGround',
    'BP_PL_Bedroll_Fiber_C.SourceItemTemplateID',
    'BasePlayerChar_C.BedRollID'
);
