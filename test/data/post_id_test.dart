import 'package:flutter_test/flutter_test.dart';
import 'package:nmbxd/app/data/models/post.dart';
import 'package:nmbxd/app/data/models/reply.dart';
import 'package:nmbxd/app/data/models/tagged_post.dart';
import 'package:nmbxd/app/utils/extensions.dart';

void main() {
  group('64-bit JS-safe post index & tagged post ID packing', () {
    test('encodes and decodes page and postId without 32-bit truncation', () {
      const postId = 52940632;
      const page = 138;
      final packed = postId.postIdToPostIndex(page);

      expect(packed.pageFromPostIndex, page);
      expect(packed.postIdFromPostIndex, postId);
    });

    test('distinguishes normal post, post history, and reply history IDs', () {
      const normalId = 50000001;
      expect(normalId.isNormalPost, isTrue);
      expect(normalId.isPostHistory, isFalse);
      expect(normalId.isReplyHistory, isFalse);
      expect(normalId.postId, normalId);
      expect(normalId.historyId, isNull);

      final postHistId = PostData.getTaggedPostId(42);
      expect(postHistId.isNormalPost, isFalse);
      expect(postHistId.isPostHistory, isTrue);
      expect(postHistId.isReplyHistory, isFalse);
      expect(postHistId.historyId, 42);

      final replyHistId = ReplyData.getTaggedPostId(99);
      expect(replyHistId.isNormalPost, isFalse);
      expect(replyHistId.isPostHistory, isFalse);
      expect(replyHistId.isReplyHistory, isTrue);
      expect(replyHistId.historyId, 99);

      final tagged = TaggedPost(
        id: replyHistId,
        forumId: 4,
        postTime: DateTime.utc(2026, 12, 20),
        userHash: 'AbCdEf1',
        name: '',
        title: '',
        content: '测试',
        isAdmin: false,
        hasImage: false,
        taggedTime: DateTime.utc(2026, 12, 20),
        tags: [1],
      );
      final updated = tagged.copyWithId(256);
      expect(updated.id.isReplyHistory, isTrue);
      expect(updated.id.historyId, 256);
    });
  });
}
