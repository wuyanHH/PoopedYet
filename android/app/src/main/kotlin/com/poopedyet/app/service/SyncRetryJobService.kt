package com.poopedyet.app.service

import android.app.job.JobInfo
import android.app.job.JobParameters
import android.app.job.JobScheduler
import android.app.job.JobService
import android.content.ComponentName
import android.content.Context
import android.util.Log
import com.poopedyet.app.widget.WidgetActionRunner

/**
 * 后台离线/弱网排便变更可靠补推服务（基于 Android 原生 JobScheduler，零三方依赖）。
 *
 * 触发时机：
 * - 桌面小组件 / 通知栏 / 快捷磁贴后台直传云同步失败、超时或被连点打断时；
 * - 主 App 切入后台（paused / detached）时本地 `sync_outbox` 仍有未上传变更时。
 *
 * 执行策略：
 * - 仅在有可用网络（`NETWORK_TYPE_ANY`）时唤醒；
 * - 复用 [WidgetActionRunner.enqueueSyncOnly] 的单引擎串行队列，绝不并发开启第二个 Dart 引擎；
 * - 失败时交由系统按指数退避（30s -> 60s -> 120s...）自动重试，一旦成功立即注销任务。
 */
class SyncRetryJobService : JobService() {

    override fun onStartJob(params: JobParameters): Boolean {
        Log.i(TAG, "启动后台排便增量补推任务 (jobId=${params.jobId})")
        WidgetActionRunner.enqueueSyncOnly(applicationContext) { syncSucceeded ->
            Log.i(TAG, "后台补推任务结束: syncSucceeded=$syncSucceeded")
            // 同步失败时 needsReschedule=true，交由系统按指数退避自动再次尝试
            runCatching { jobFinished(params, !syncSucceeded) }
        }
        return true
    }

    override fun onStopJob(params: JobParameters): Boolean {
        Log.w(TAG, "后台补推任务被系统中断，等待重新调度")
        return true
    }

    companion object {
        private const val TAG = "SyncRetryJob"
        const val JOB_ID = 9528

        private const val MIN_LATENCY_MS = 10_000L
        private const val INITIAL_BACKOFF_MS = 30_000L

        /**
         * 排入一次联网后自动执行的后台补推任务（幂等：已存在同 JOB_ID 任务时不重复重置计时）。
         */
        fun schedule(context: Context) {
            val appCtx = context.applicationContext
            val scheduler = appCtx.getSystemService(Context.JOB_SCHEDULER_SERVICE) as? JobScheduler
                ?: return
            // 若系统队列中已有待执行的同 ID 补推任务，避免频繁重置延迟计时器
            if (scheduler.getPendingJob(JOB_ID) != null) {
                return
            }
            val component = ComponentName(appCtx, SyncRetryJobService::class.java)
            val persistedResult = runCatching {
                val job = JobInfo.Builder(JOB_ID, component)
                    .setRequiredNetworkType(JobInfo.NETWORK_TYPE_ANY)
                    .setMinimumLatency(MIN_LATENCY_MS)
                    .setBackoffCriteria(INITIAL_BACKOFF_MS, JobInfo.BACKOFF_POLICY_EXPONENTIAL)
                    .setPersisted(true)
                    .build()
                scheduler.schedule(job)
            }
            if (persistedResult.isSuccess && persistedResult.getOrNull() == JobScheduler.RESULT_SUCCESS) {
                Log.i(TAG, "已排入持久化后台补推任务 (jobId=$JOB_ID)")
                return
            }
            // 兼容部分对 persisted Job 有限制的定制 ROM，降级为非持久化调度
            runCatching {
                val fallbackJob = JobInfo.Builder(JOB_ID, component)
                    .setRequiredNetworkType(JobInfo.NETWORK_TYPE_ANY)
                    .setMinimumLatency(MIN_LATENCY_MS)
                    .setBackoffCriteria(INITIAL_BACKOFF_MS, JobInfo.BACKOFF_POLICY_EXPONENTIAL)
                    .setPersisted(false)
                    .build()
                val res = scheduler.schedule(fallbackJob)
                Log.i(TAG, "已排入非持久化后台补推任务 (res=$res)")
            }.onFailure { err ->
                Log.w(TAG, "调度后台补推任务失败: ${err.message}")
            }
        }

        /** 取消待执行的后台补推任务（通常在本地 sync_outbox 已清空后调用）。 */
        fun cancel(context: Context) {
            val appCtx = context.applicationContext
            val scheduler = appCtx.getSystemService(Context.JOB_SCHEDULER_SERVICE) as? JobScheduler
                ?: return
            runCatching {
                scheduler.cancel(JOB_ID)
            }
        }
    }
}
