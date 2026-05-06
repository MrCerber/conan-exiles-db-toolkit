.print ''
.print '=== [REMOVE-BEDROLLS] Удаление спальников ==='
DELETE FROM properties WHERE name IN (
    'BP_PL_Bedroll_Fiber_C.HasHitGround',
    'BP_PL_Bedroll_Fiber_C.SourceItemTemplateID',
    'BasePlayerChar_C.BedRollID'
);
