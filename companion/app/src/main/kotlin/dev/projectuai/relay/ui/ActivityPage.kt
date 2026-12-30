package dev.projectuai.relay.ui

import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import dev.projectuai.relay.protocol.JobActivity
import java.text.DateFormat
import java.util.Date

@Composable
internal fun ActivityPage(ui: RelayUi) {
    val activity = ui.activity
    PageTitle("Activity")
    if (activity.acceptedJobs == 0) {
        Column(Modifier.fillMaxWidth().padding(vertical = 48.dp, horizontal = 24.dp), horizontalAlignment = Alignment.CenterHorizontally,
            verticalArrangement = Arrangement.spacedBy(10.dp)) {
            RelayEmblem(Mood.OFF, Modifier.size(84.dp))
            Text("No replies yet", Modifier.padding(top = 8.dp), style = MaterialTheme.typography.titleMedium)
            Text(if (ui.running) "Send a message in Project UAI and it shows up here." else "Start the relay, then send a message in Project UAI.",
                style = MaterialTheme.typography.bodyMedium, color = MaterialTheme.colorScheme.onSurfaceVariant, textAlign = TextAlign.Center)
        }
        return
    }
    Panel {
        Row(Modifier.fillMaxWidth().padding(vertical = 16.dp)) {
            // An error page from the provider is a finished request, but not a reply.
            val failed = activity.failedJobs + activity.refusedJobs
            Total(activity.completedJobs - activity.refusedJobs, "Replies", Modifier.weight(1f))
            Total(failed, "Failed", Modifier.weight(1f), alarm = failed > 0)
            Total(activity.cancelledJobs, "Stopped", Modifier.weight(1f))
        }
    }
    Section("Since the relay started") {
        activity.recent.forEachIndexed { index, job ->
            if (index > 0) RowLine()
            JobRow(job, ui.now)
        }
    }
    Text("Shown only on this phone. Your messages and keys are never kept here.", Modifier.fillMaxWidth().padding(horizontal = 12.dp),
        style = MaterialTheme.typography.bodySmall, color = LocalRelayColors.current.quiet, textAlign = TextAlign.Center)
}

@Composable
private fun Total(value: Int, label: String, modifier: Modifier, alarm: Boolean = false) {
    Column(modifier.semantics(mergeDescendants = true) {}, horizontalAlignment = Alignment.CenterHorizontally, verticalArrangement = Arrangement.spacedBy(2.dp)) {
        Text(value.toString(), fontSize = 26.sp, lineHeight = 32.sp, fontWeight = FontWeight.SemiBold,
            color = if (alarm) MaterialTheme.colorScheme.error else MaterialTheme.colorScheme.onSurface)
        Text(label, style = MaterialTheme.typography.labelMedium, color = LocalRelayColors.current.quiet)
    }
}

@Composable
internal fun JobRow(job: JobActivity, now: Long, onClick: (() -> Unit)? = null) {
    val tone = jobTone(job)
    Row(Modifier.fillMaxWidth().then(if (onClick != null) Modifier.clickable(onClickLabel = "Show all replies", onClick = onClick) else Modifier)
        .padding(horizontal = 16.dp, vertical = 13.dp).semantics(mergeDescendants = true) {},
        horizontalArrangement = Arrangement.spacedBy(12.dp)) {
        Dot(when (tone) {
            JobTone.ACTIVE -> LocalRelayColors.current.brand
            JobTone.GOOD -> LocalRelayColors.current.good
            JobTone.BAD -> MaterialTheme.colorScheme.error
            JobTone.QUIET -> MaterialTheme.colorScheme.outline
        }, Modifier.padding(top = 7.dp))
        Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(3.dp)) {
            Text(jobTitle(job), style = MaterialTheme.typography.bodyLarge, maxLines = 1, overflow = TextOverflow.Ellipsis)
            Text(jobSummary(job), style = MaterialTheme.typography.bodySmall, color = if (tone == JobTone.BAD) MaterialTheme.colorScheme.error
                else MaterialTheme.colorScheme.onSurfaceVariant)
            Text(job.provider + if (job.receivedBytes > 0) "  ·  ${dataSize(job.receivedBytes)}" else "", style = MaterialTheme.typography.bodySmall,
                color = LocalRelayColors.current.quiet, maxLines = 1, overflow = TextOverflow.Ellipsis)
        }
        Column(horizontalAlignment = Alignment.End, verticalArrangement = Arrangement.spacedBy(3.dp)) {
            Text(elapsed((if (job.finishedAt > 0) job.finishedAt else now) - job.startedAt), style = MaterialTheme.typography.labelLarge)
            Text(DateFormat.getTimeInstance(DateFormat.SHORT).format(Date(job.startedAt)), style = MaterialTheme.typography.bodySmall,
                color = LocalRelayColors.current.quiet)
        }
    }
}
