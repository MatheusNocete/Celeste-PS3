using System.Collections.Generic;

namespace System.Runtime.Serialization {
    public interface ISerializable {
        void GetObjectData(SerializationInfo info, StreamingContext context);
    }

    public enum StreamingContextStates {
        CrossProcess = 1, CrossMachine = 2, File = 4, Persistence = 8,
        Remoting = 16, Other = 32, Clone = 64, CrossAppDomain = 128, All = 255
    }

    public struct StreamingContext {
        private readonly StreamingContextStates state;
        private readonly object context;

        public StreamingContext(StreamingContextStates state) : this(state, null) { }

        public StreamingContext(StreamingContextStates state, object context) {
            this.state = state;
            this.context = context;
        }

        public StreamingContextStates State { get { return state; } }
        public object Context { get { return context; } }
    }

    public sealed class SerializationInfo {
        private readonly Dictionary<string, object> values = new Dictionary<string, object>();

        public void AddValue(string name, object value) { values.Add(name, value); }
        public void AddValue(string name, object value, Type type) { AddValue(name, value); }
        public void AddValue(string name, int value) { AddValue(name, (object)value); }
        public object GetValue(string name, Type type) { return values[name]; }
        public int GetInt32(string name) { return (int)values[name]; }
        public string GetString(string name) { return (string)values[name]; }
    }
}

namespace System {
    using Runtime.Serialization;

    public partial class Exception : ISerializable {
        protected Exception(SerializationInfo info, StreamingContext context) {
            if (info == null) throw new ArgumentNullException("info");
            message = info.GetString("Message");
            innerException = (Exception)info.GetValue("InnerException", typeof(Exception));
            hresult = info.GetInt32("HResult");
        }

        public virtual void GetObjectData(SerializationInfo info, StreamingContext context) {
            if (info == null) throw new ArgumentNullException("info");
            info.AddValue("Message", message);
            info.AddValue("InnerException", innerException, typeof(Exception));
            info.AddValue("HResult", hresult);
        }
    }

    public partial class SystemException {
        protected SystemException(SerializationInfo info, StreamingContext context) : base(info, context) { }
    }
}
