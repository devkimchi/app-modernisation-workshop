# Setup and Testing Guide for Notification System

## Prerequisites

1. **.NET 10 SDK** (see `global.json`). MSMQ is no longer used, so no Windows feature is needed.

2. **Optional: Azure Service Bus**:
   - In Development the app uses an in-process queue when `ServiceBus:FullyQualifiedNamespace` is empty
   - To test against Azure, set the namespace and sign in with a developer account (for example `az login`)
   - The account needs the *Azure Service Bus Data Sender* and *Azure Service Bus Data Receiver* roles on the queue

## Building the Project

Run from the app root:

```powershell
# PowerShell
dotnet build ContosoUniversity.sln
```

## Testing the Notification System

### Step 1: Run the Application
1. Run `dotnet run -e ASPNETCORE_ENVIRONMENT=Development` (see `README.md` for the database connection string)
2. Open the URL shown in the console

### Step 2: Open the Application
1. The application has no sign-in
2. Every page polls for notifications

### Step 3: Access Notification Dashboard
1. Click "Notifications" in the main navigation menu
2. This page explains the notification system and provides test links

### Step 4: Test Notifications
1. **Create a Student**:
   - Click "Students" → "Create New"
   - Fill in the form and submit
   - Watch for a green notification in the top-right corner

2. **Edit a Student**:
   - Go to Students list, click "Edit" on any student
   - Make changes and save
   - Watch for a blue notification

3. **Delete a Student**:
   - Go to Students list, click "Delete" on any student
   - Confirm deletion
   - Watch for an orange notification

4. **Test Other Entities**:
   - Repeat the same process for Courses, Instructors, and Departments
   - Each operation should trigger appropriate notifications

### Step 5: Verify the Queue
1. With Azure Service Bus configured, open the queue in the Azure portal
2. Check the incoming, completed and dead-lettered message counts
3. In Development without a namespace there is no queue to inspect

## Troubleshooting

### No Notifications Appearing
1. **Check Browser Console**: Press F12 and look for JavaScript errors
2. **Check Network Tab**: Verify calls to `/Notifications/GetNotifications` are happening
3. **Check Service Bus**: Verify the namespace setting, the queue and its dead-letter count

### Service Bus Errors
1. **Unauthorized or forbidden**:
   - Give the app identity (or your developer account in Development) the *Azure Service Bus Data Sender* and *Azure Service Bus Data Receiver* roles on the queue

2. **App fails at startup outside Development**:
   - Set `ServiceBus:FullyQualifiedNamespace`

3. **Connection errors**:
   - Allow outbound AMQP (TCP port 5671) to `*.servicebus.windows.net`

### JavaScript Not Loading
1. **Layout Check**: `notifications.js` is loaded on every page by `Views/Shared/_Layout.cshtml`
2. **File Paths**: Verify `notifications.js` and `notifications.css` files exist
3. **Browser Cache**: Clear cache and refresh

## Configuration Notes

- **Queue**: `ServiceBus:QueueName` (default `notifications`)
- **Polling Interval**: JavaScript checks for new notifications every 5 seconds
- **Auto-dismiss**: Notifications automatically disappear after 1 minute (60 seconds)
- **Max Notifications**: Maximum of 5 notifications shown simultaneously

## Production Considerations

For production deployment:

1. **Service Bus Setup**: Create the namespace and queue with the infrastructure (`infra/`), with local authentication disabled
2. **Permissions**: Give the app's managed identity the *Azure Service Bus Data Sender* and *Azure Service Bus Data Receiver* roles on the queue
3. **Monitoring**: Monitor queue length, dead-lettered messages and message processing
4. **Duplicates**: Duplicate suppression is kept in memory per app instance; Service Bus duplicate detection is not enabled on the queue
5. **Single instance**: Received notifications are kept in the memory of the instance that processed them, so `infra/resources.bicep` limits the web app to one replica (`maxReplicas: 1`) and scales it to zero when idle. Notifications that no page has fetched are lost when the replica stops

## Development Tips

- Notifications are designed to be non-blocking - Service Bus failures won't break main operations (sends time out after `ServiceBus:SendTimeoutSeconds`)
- Debug output shows notification send/receive operations
- Use notification dashboard to understand system behavior
- Test with multiple admin users to verify isolation
