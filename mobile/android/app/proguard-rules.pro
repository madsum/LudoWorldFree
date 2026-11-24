# WorkManager 2.7.0 (transitively included by Google Mobile Ads 25.5.0)
# instantiates its Room database implementation reflectively. Preserve both
# database classes and their no-argument constructors in release builds.
-keep class androidx.work.impl.WorkDatabase { *; }
-keep class androidx.work.impl.WorkDatabase_Impl { *; }
