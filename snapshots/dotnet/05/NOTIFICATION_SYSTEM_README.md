# Real-Time Admin Notification System

This project now includes a real-time notification system that alerts administrators whenever entity operations (create, update, delete) are performed in the system.

## Overview

The notification system uses an **Azure Service Bus** queue as the underlying technology to provide reliable, real-time notifications to administrators. The web app both sends and receives the messages; there is no separate worker. In Development, when `ServiceBus:FullyQualifiedNamespace` is empty, an in-process queue is used instead.

## Features

- **Real-time notifications**: Admins receive immediate notifications when entities are modified
- **Entity coverage**: Monitors Students, Courses, Instructors, and Departments
- **Operation tracking**: Tracks CREATE, UPDATE, and DELETE operations
- **Admin-only**: Only users with administrator role receive notifications
- **Non-intrusive UI**: Notifications appear in the top-right corner with auto-dismiss
- **Reliable delivery**: Service Bus peek-lock delivery with retries and dead-lettering

## How It Works

### Backend Components

1. **NotificationService**: Builds notifications, publishes them through `INotificationPublisher` and hands received ones to the UI
2. **ServiceBusNotificationPublisher**: Sends each notification as a JSON message with a unique `MessageId`
3. **NotificationConsumer**: Background service inside the web app that receives messages (peek-lock, manual settlement)
4. **NotificationMessageHandler**: Applies the complete, abandon, dead-letter and duplicate rules
5. **BaseController**: Base class that all controllers inherit from to send notifications
6. **Notification Model**: Entity to represent notification data
7. **NotificationsController**: API endpoints for retrieving notifications

### Frontend Components

1. **notifications.css**: Styling for notification UI elements
2. **notifications.js**: JavaScript polling system that checks for new notifications
3. **Layout integration**: Admin-only inclusion of notification assets

### Technology Stack

- **Azure Service Bus**: Message queue (managed identity, no connection string)
- **Entity Framework**: Data access for notification persistence
- **ASP.NET Core MVC (.NET 10)**: Web framework
- **JavaScript/jQuery**: Frontend polling and UI updates
- **Bootstrap**: UI styling

## Configuration

The notification system is configured in the `ServiceBus` section of `appsettings.json` or with environment variables such as `ServiceBus__FullyQualifiedNamespace`:

```json
"ServiceBus": {
  "FullyQualifiedNamespace": "<namespace>.servicebus.windows.net",
  "QueueName": "notifications",
  "MaxDeliveryAttempts": 5,
  "ProcessingTimeoutSeconds": 30,
  "SendTimeoutSeconds": 10
}
```

The app's managed identity needs the *Azure Service Bus Data Sender* and *Azure Service Bus Data Receiver* roles on the queue.

## Queue Details

- **Queue**: `notifications` (`ServiceBus:QueueName`), created by the infrastructure (`infra/resources.bicep`), not by the app
- **Delivery**: Peek-lock; complete on success, abandon on failure or timeout, dead-letter for malformed messages or after `MaxDeliveryAttempts`
- **Duplicates**: The same `MessageId` is shown once within `DuplicateWindowMinutes` (kept in memory per app instance)
- **Message Format**: JSON serialized notification objects (`ContentType: application/json`)

## Usage

### For Administrators

1. Log in with an administrator account
2. Navigate to **Notifications** in the main menu to view the dashboard
3. Perform any CRUD operation on entities (Students, Courses, Instructors, Departments)
4. Watch for notifications appearing in the top-right corner
5. Notifications auto-dismiss after 1 minute or can be manually closed

### For Developers

To add notification support to a new controller:

1. Inherit from `BaseController` instead of `Controller`
2. Remove the private `SchoolContext db` declaration (handled by base class)
3. Call `SendEntityNotification()` after successful save operations:

```csharp
// Example: After creating a student
db.Students.Add(student);
db.SaveChanges();
SendEntityNotification("Student", student.ID.ToString(), EntityOperation.CREATE);
```

## Notification Types

- **CREATE**: Green notification for entity creation
- **UPDATE**: Blue notification for entity updates  
- **DELETE**: Orange notification for entity deletion

## System Requirements

- .NET 10 SDK (any operating system); the app runs on Linux Azure Container Apps
- Azure Service Bus namespace with a queue (not needed in Development, which can use the in-process queue)
- Azure SQL Database (for Entity Framework Core)

## Testing the System

1. Access the **Notifications** dashboard from the admin menu
2. Click on any of the "Create new..." buttons provided
3. Complete a create/edit/delete operation
4. Observe the notification appearing in the top-right corner

## Troubleshooting

### Common Issues

1. **App does not start outside Development**: Set `ServiceBus:FullyQualifiedNamespace`
2. **Unauthorized errors in the log**: Give the app identity the *Azure Service Bus Data Sender* and *Azure Service Bus Data Receiver* roles on the queue
3. **No notifications appearing**: Check browser console for JavaScript errors
4. **Messages in the dead-letter queue**: They were malformed or failed `MaxDeliveryAttempts` times; inspect them in the Azure portal

### Development Notes

- Sending is bounded by `ServiceBus:SendTimeoutSeconds`, so notifications won't block main operations if Service Bus fails
- Failed notification sends are logged to debug output but don't affect user operations
- JavaScript polling occurs every 5 seconds
- Maximum of 5 notifications are displayed simultaneously

## Architecture Benefits

- **Decoupled**: Service Bus ensures notifications don't affect main application performance
- **Reliable**: Messages stay in the queue until the app receives them; received notifications wait in memory for the UI, so a restart can drop the ones not shown yet
- **Scalable**: Can easily extend to support multiple administrators
- **Maintainable**: Clear separation between notification logic and business logic

## Future Enhancements

Potential improvements for production use:

1. **SignalR integration**: Real-time push notifications instead of polling
2. **Email notifications**: Send email alerts for critical operations
3. **Notification persistence**: Store notifications in database for audit trail
4. **User preferences**: Allow admins to configure notification types
5. **Batch operations**: Group related notifications to reduce noise
6. **Advanced filtering**: Filter notifications by entity type or operation
